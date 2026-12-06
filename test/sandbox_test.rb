# Sandbox test of redmine_wiki_page_access. Runs ONLY in a throwaway
# container with its own SQLite database and no network: it writes freely.
# It aborts on any other database. Rerun it after every Redmine upgrade:
#
#   docker run --rm --network none --memory 1g -e REDMINE_PLUGINS_MIGRATE=1 \
#     -v <plugin dir>:/usr/src/redmine/plugins/redmine_wiki_page_access:ro \
#     [-v <other plugin dir>:/usr/src/redmine/plugins/<other plugin>:ro] \
#     <redmine image> \
#     rails runner -e production /usr/src/redmine/plugins/redmine_wiki_page_access/test/sandbox_test.rb
#
# Mount the other plugins the real Redmine runs, to test them together.

$pass = 0
$fail = 0
def check(name, ok, detail = nil)
  if ok
    $pass += 1
    puts "PASS #{name}"
  else
    $fail += 1
    puts "FAIL #{name}#{detail ? " -- #{detail}" : ''}"
  end
end

abort 'not a sandbox' unless ActiveRecord::Base.connection.adapter_name =~ /sqlite/i

Redmine::DefaultData::Loader.load('en') rescue nil
Setting.rest_api_enabled = '1'
Setting.login_required = '1'
Setting.default_projects_modules = %w(issue_tracking wiki)
ActionController::Base.allow_forgery_protection = false
ActiveJob::Base.queue_adapter = :inline
ActionMailer::Base.delivery_method = :test
ActionMailer::Base.perform_deliveries = true
Setting.notified_events = %w(wiki_content_added wiki_content_updated)

Access = RedmineWikiPageAccess::Access
PASSWORD = 'sandbox-pass-123'

admin = User.find_by(login: 'admin')
admin.password = admin.password_confirmation = PASSWORD
admin.must_change_passwd = false
admin.save!
User.current = admin

check 'plugin registered', Redmine::Plugin.installed?(:redmine_wiki_page_access)
check 'tables exist', %w(wiki_page_access_restrictions wiki_page_access_pages wiki_page_access_changes).all? {|t| ActiveRecord::Base.connection.table_exists?(t)}
check 'self-check clean', RedmineWikiPageAccess.self_check.empty?, RedmineWikiPageAccess.self_check.inspect

# Missing tables outside a migration are reported, and the plugin is inert
conn = ActiveRecord::Base.connection
conn.rename_table('wiki_page_access_pages', 'rwpa_hidden_pages')
RedmineWikiPageAccess.reset_ready!
missing = RedmineWikiPageAccess.self_check
check 'self-check reports missing tables', missing.any? {|p| p.include?('tables are missing')}, missing.inspect
check 'missing tables: plugin inert', !RedmineWikiPageAccess.ready?
conn.rename_table('rwpa_hidden_pages', 'wiki_page_access_pages')
RedmineWikiPageAccess.reset_ready!
check 'tables back: plugin ready, self-check clean', RedmineWikiPageAccess.ready? && RedmineWikiPageAccess.self_check.empty?

# ---------------------------------------------------------------- data
wiki_perms = %i(view_wiki_pages view_wiki_edits export_wiki_pages edit_wiki_pages rename_wiki_pages
                delete_wiki_pages delete_wiki_pages_attachments add_issues view_issues search_project
                add_issue_watchers view_wiki_page_watchers)
reader = Role.create!(name: 'Wiki reader', permissions: wiki_perms)
manager = Role.create!(name: 'Wiki manager', permissions: wiki_perms + %i(edit_project manage_wiki protect_wiki_pages manage_members))

def mkuser(login, role_projects = {})
  u = User.new(firstname: login.capitalize, lastname: 'Test', mail: "#{login}@sandbox.local")
  u.login = login
  u.password = u.password_confirmation = PASSWORD
  u.must_change_passwd = false
  u.mail_notification = 'only_my_events'
  u.save!
  role_projects.each {|project, role| Member.create!(principal: u, project: project, roles: [role])}
  u
end

def mkproject(ident, modules = %w(issue_tracking wiki))
  p = Project.new(name: ident.capitalize, identifier: ident)
  p.enabled_module_names = modules
  p.trackers = Tracker.all
  p.save!
  p.reload
end

acme = mkproject('acme')
other = mkproject('other')
nowiki = mkproject('nowiki', %w(issue_tracking))
wiki = acme.reload.wiki   # Redmine creates it with the Wiki module
other.reload

def page(wiki, title, text, parent = nil)
  p = WikiPage.new(wiki: wiki, title: title, parent: parent)
  p.content = WikiContent.new(text: text, author: User.current)
  p.save!
  p
end

start = page(wiki, 'Wiki', 'Start page startword')
hub = page(wiki, 'Hub', "Hub page hubword\n\nLink [[Secret]] and [[Secret|Hidden label]] and [[Drafts]].\n\n" \
                        "{{include(Secret)}}\n\n{{child_pages(Secret)}}\n\n{{recent_pages}}\n\n{{child_pages}}")
child = page(wiki, 'Child', 'Child page childword', hub)
grand = page(wiki, 'Grandchild', 'Grandchild page', child)
drafts = page(wiki, 'Drafts', 'Drafts page')
secret = page(wiki, 'Secret', 'Secret page secretword')
secret_child = page(wiki, 'Secret_child', 'Secret child', secret)
listed = page(wiki, 'Listed', 'Listed page under a hidden parent', secret)
page(wiki, 'Sidebar', 'Sidebar text sidebarword')
secret.content.text = 'Secret page secretword, version 2'
secret.content.save!
other_page = page(other.wiki, 'Other', "Other wiki: [[acme:Secret]] and [[acme:Hub]]\n\n{{include(acme:Secret)}}")

att_file = Rack::Test::UploadedFile.new(StringIO.new('secret attachment'), 'text/plain', original_filename: 'secret.txt') rescue nil
secret_att = Attachment.create!(container: secret, file: StringIO.new('secret attachment'), filename: 'secret.txt', author: admin)
hub_att = Attachment.create!(container: hub, file: StringIO.new('hub attachment'), filename: 'hub.txt', author: admin)

unr = mkuser('unr', acme => reader, other => reader)
r1 = mkuser('rone', acme => reader, other => reader)     # Drafts (no child pages) and Listed
r2 = mkuser('rtwo', acme => reader, other => reader)     # Hub and Drafts, with child pages
remp = mkuser('rempty', acme => reader)
mgr = mkuser('mgr', acme => manager, nowiki => manager)
cand = mkuser('cand', acme => reader)

def restrict(project, user, list)
  r = WikiPageAccessRestriction.new(project: project, principal: user)
  r.save_pages(list)
  Access.reset!
  r
end
restrict(acme, r1, drafts.id => false, listed.id => true)
restrict(acme, r2, hub.id => true, drafts.id => true)
temp = page(wiki, 'Temp', 'Temporary page')
restrict(acme, remp, temp.id => false)

issue = Issue.create!(project: acme, tracker: acme.trackers.first, status: IssueStatus.first,
                      priority: IssuePriority.first || IssuePriority.create!(name: 'Normal', is_default: true),
                      author: admin, subject: 'Issue', description: 'See [[Secret]] and [[Hub]].')

# ---------------------------------------------------------------- helpers
def session_for(user)
  s = ActionDispatch::Integration::Session.new(Rails.application)
  s.host! 'sandbox.local'
  s.post '/login', params: {username: user.login, password: PASSWORD}
  raise "login failed for #{user.login}: #{s.response.status}" unless s.response.status == 302 && s.response.location !~ /login/
  s
end

def api(user, method, path, params = nil)
  s = ActionDispatch::Integration::Session.new(Rails.application)
  s.host! 'sandbox.local'
  headers = {'X-Redmine-API-Key' => user.api_key}
  if params
    headers['CONTENT_TYPE'] = 'application/json'
    s.send(method, path, params: params.to_json, headers: headers)
  else
    s.send(method, path, headers: headers)
  end
  s.response
end

S = {}
def s(user)
  S[user.login] ||= session_for(user)
end

def get(user, path)
  s(user).get path
  s(user).response
end

def body_of(user, path)
  get(user, path).body
end

# ---------------------------------------------------------------- the rule
check 'r2 sees Hub, Child, Grandchild, Drafts', [hub, child, grand, drafts].all? {|p| p.visible?(r2)}
check 'r2 does not see Secret, start page, Listed', [secret, start, listed, secret_child].none? {|p| p.visible?(r2)}
check 'r1 sees Drafts and Listed only', drafts.visible?(r1) && listed.visible?(r1) && !hub.visible?(r1) && !secret.visible?(r1)
check 'unrestricted user sees all', [hub, secret, listed].all? {|p| p.visible?(unr)}
check 'admin sees all', [hub, secret, listed].all? {|p| p.visible?(admin)}
check 'restriction in acme does not touch other wiki', other_page.visible?(r2)

# ---------------------------------------------------------------- wiki actions
check 'r2 show Hub 200', get(r2, '/projects/acme/wiki/Hub').status == 200
check 'r2 show Secret 404', get(r2, '/projects/acme/wiki/Secret').status == 404
check 'unr show Secret 200', get(unr, '/projects/acme/wiki/Secret').status == 200
%w(edit history 1/annotate 2/diff rename Secret.pdf Secret.html Secret.txt 1).each do |action|
  path = action.start_with?('Secret.') ? "/projects/acme/wiki/#{action}" : "/projects/acme/wiki/Secret/#{action}"
  check "r2 GET #{path} 404", get(r2, path).status == 404, get(r2, path).status
end
s(r2).post '/projects/acme/wiki/Secret/add_attachment'
check 'r2 add_attachment Secret 404', s(r2).response.status == 404, s(r2).response.status
s(r2).post '/projects/acme/wiki/Secret/preview', params: {content: {text: 'x'}}
check 'r2 preview Secret 404', s(r2).response.status == 404, s(r2).response.status
s(r2).post '/projects/acme/wiki/Secret/protect', params: {protected: 1}
check 'r2 protect Secret refused (no permission: 403, as core)', [403, 404].include?(s(r2).response.status), s(r2).response.status
s(r2).put '/projects/acme/wiki/Secret', params: {content: {text: 'overwritten', version: 2}}
check 'r2 update Secret 404', s(r2).response.status == 404 && secret.reload.content.text !~ /overwritten/, s(r2).response.status
s(r2).delete '/projects/acme/wiki/Secret'
check 'r2 destroy Secret 404', s(r2).response.status == 404 && WikiPage.exists?(secret.id), s(r2).response.status
s(r2).delete '/projects/acme/wiki/Secret/2'
check 'r2 destroy_version Secret 404', s(r2).response.status == 404, s(r2).response.status

r = get(r2, '/projects/acme/wiki')
check 'r2 start page hidden: redirect to index', r.status == 302 && r.location =~ %r{/projects/acme/wiki/index}, "#{r.status} #{r.location}"
check 'unr start page shown', get(unr, '/projects/acme/wiki').status == 200

# rename with redirect: old title must not redirect a restricted user
User.current = admin
secret.reload
secret.title = 'Secret_renamed'
secret.redirect_existing_links = true
secret.save!
r = get(r2, '/projects/acme/wiki/Secret')
check 'r2 old title of a hidden page: 404, no redirect', r.status == 404, "#{r.status} #{r.location}"
check 'unr old title redirects', get(unr, '/projects/acme/wiki/Secret').status == 302
secret.title = 'Secret'
secret.save!
WikiRedirect.where(wiki_id: wiki.id).delete_all

# ---------------------------------------------------------------- indexes, export, API
b = body_of(r2, '/projects/acme/wiki/index')
check 'r2 index lists allowed pages', %w(Hub Child Grandchild Drafts).all? {|t| b.include?(">#{t}<")}, b.scan(/pages-hierarchy.*/m).first.to_s[0, 300]
check 'r2 index hides others', %w(Secret Listed Sidebar Temp).none? {|t| b.include?(">#{t}<")}
b = body_of(r1, '/projects/acme/wiki/index')
check 'r1 index shows Listed (parent hidden) at top', b.include?('>Listed<') && !b.include?('>Secret<')
b = body_of(r2, '/projects/acme/wiki/date_index')
check 'r2 date index hides Secret', b.include?('>Hub<') && !b.include?('>Secret<')
r = get(r2, '/projects/acme/wiki/export')
check 'r2 HTML export has Hub, not Secret', r.status == 200 && r.body.include?('hubword') && !r.body.include?('secretword'), r.status
check 'r2 HTML export: link to Secret is plain text', r.body !~ /<a[^>]*Secret/ && r.body !~ /wiki-page new/
check 'unr HTML export has Secret', body_of(unr, '/projects/acme/wiki/export').include?('secretword')
check 'r2 PDF export 200', get(r2, '/projects/acme/wiki/export.pdf').status == 200

r = api(r2, :get, '/projects/acme/wiki/index.json')
titles = JSON.parse(r.body)['wiki_pages'].map {|p| p['title']} rescue []
check 'API index r2', titles.sort == %w(Child Drafts Grandchild Hub), titles.inspect
r = api(r1, :get, '/projects/acme/wiki/index.json')
lp = (JSON.parse(r.body)['wiki_pages'].detect {|p| p['title'] == 'Listed'} rescue nil)
check 'API index r1: Listed without its hidden parent', lp && !lp.key?('parent'), lp.inspect
r = api(r1, :get, '/projects/acme/wiki/Listed.json')
check 'API show r1 Listed: no hidden parent', r.status == 200 && !JSON.parse(r.body)['wiki_page'].key?('parent'), r.body[0, 200]
r = api(unr, :get, '/projects/acme/wiki/Listed.json')
check 'API show unr Listed: parent shown', JSON.parse(r.body)['wiki_page'].dig('parent', 'title') == 'Secret'
check 'API show r2 Secret 404', api(r2, :get, '/projects/acme/wiki/Secret.json').status == 404
check 'API show r2 Secret version 404', api(r2, :get, '/projects/acme/wiki/Secret/1.json').status == 404
r = api(r2, :put, '/projects/acme/wiki/Secret.json', {wiki_page: {text: 'api overwrite'}})
check 'API update r2 Secret 404', r.status == 404 && secret.reload.content.text !~ /api overwrite/, r.status
check 'API delete r2 Secret 404', api(r2, :delete, '/projects/acme/wiki/Secret.json').status == 404 && WikiPage.exists?(secret.id)

# ---------------------------------------------------------------- new pages
r = api(r2, :put, '/projects/acme/wiki/Top_new.json', {wiki_page: {text: 'top'}})
check 'API r2 new top-level page refused', r.status == 422 && !wiki.pages.exists?(title: 'Top_new'), "#{r.status} #{r.body}"
check 'API r2 refusal names the rule', r.body.include?('only under'), r.body
r = api(r2, :put, '/projects/acme/wiki/Hub_new.json', {wiki_page: {text: 'new', parent_title: 'Hub'}})
check 'API r2 new page under Hub created', r.status == 201, "#{r.status} #{r.body}"
hub_new = wiki.pages.find_by(title: 'Hub_new')
check 'new child page visible to r2 at once', hub_new && hub_new.visible?(r2)
r = api(r1, :put, '/projects/acme/wiki/Drafts_new.json', {wiki_page: {text: 'new', parent_title: 'Drafts'}})
check 'API r1 new page under Drafts (no child pages) refused', r.status == 422, r.status
check 'r2 GET missing page with parent Drafts: edit form', get(r2, '/projects/acme/wiki/Brand_new?parent=Drafts').status == 200
check 'r2 GET missing page without parent: 404', get(r2, '/projects/acme/wiki/Brand_new').status == 404
check 'r2 GET missing page under hidden parent: 404', get(r2, '/projects/acme/wiki/Brand_new?parent=Secret').status == 404
check 'r1 GET missing page under Drafts: 404', get(r1, '/projects/acme/wiki/Brand_new?parent=Drafts').status == 404
s(r2).put '/projects/acme/wiki/Web_top', params: {content: {text: 'web top'}}
check 'web r2 new top-level page refused, error shown', s(r2).response.status == 200 && s(r2).response.body.include?('only under') && !wiki.pages.exists?(title: 'Web_top'), s(r2).response.status
check 'unr new top-level page allowed', api(unr, :put, '/projects/acme/wiki/Unr_top.json', {wiki_page: {text: 'x'}}).status == 201

# ---------------------------------------------------------------- moves
s(r2).post '/projects/acme/wiki/Child/rename', params: {wiki_page: {title: 'Child', parent_id: secret.id}}
check 'r2 move Child under hidden Secret refused', child.reload.parent_id == hub.id && s(r2).response.body.include?('only be moved'), s(r2).response.status
s(r2).post '/projects/acme/wiki/Grandchild/rename', params: {wiki_page: {title: 'Grandchild', parent_id: ''}}
check 'r2 move Grandchild to top refused (not listed)', grand.reload.parent_id == child.id
s(r2).post '/projects/acme/wiki/Grandchild/rename', params: {wiki_page: {title: 'Grandchild', parent_id: drafts.id}}
check 'r2 move Grandchild under Drafts allowed', grand.reload.parent_id == drafts.id, s(r2).response.status
grand.update_column(:parent_id, child.id)
Access.reset!
s(r1).post '/projects/acme/wiki/Listed/rename', params: {wiki_page: {title: 'Listed', parent_id: drafts.id}}
check 'r1 move Listed under Drafts allowed (listed itself)', listed.reload.parent_id == drafts.id
listed.update_column(:parent_id, secret.id)
Access.reset!
s(r2).post '/projects/acme/wiki/Child/rename', params: {wiki_page: {title: 'Child', wiki_id: other.wiki.id}}
check 'r2 move Child to another project refused', child.reload.wiki_id == wiki.id
b = body_of(r2, '/projects/acme/wiki/Child/rename')
check 'r2 rename form: parent select without Secret', b.include?('Drafts') && b !~ /<option[^>]*>[^<]*Secret</
check 'r2 rename form: project select only acme', b !~ /<option[^>]*>Other</
b = body_of(r2, '/projects/acme/wiki/Hub/edit')
check 'r2 edit form: parent select without Secret', b !~ /<option[^>]*>[^<]*Secret</

# ---------------------------------------------------------------- delete
reader.add_permission!(:manage_wiki)
s(r2).post '/projects/acme/wiki/destroy', params: {confirm: 1}
check 'r2 (with Manage wiki) delete whole wiki refused', s(r2).response.status == 403 && Wiki.exists?(wiki.id), s(r2).response.status
reader.remove_permission!(:manage_wiki)
s(r2).delete '/projects/acme/wiki/Hub'
check 'r2 delete Hub (has child pages) refused 403', s(r2).response.status == 403 && WikiPage.exists?(hub.id), s(r2).response.status
s(r2).delete '/projects/acme/wiki/Hub_new'
check 'r2 delete leaf page allowed', !WikiPage.exists?(hub_new.id), s(r2).response.status

# ---------------------------------------------------------------- search, activity, autocomplete
b = body_of(r2, '/projects/acme/search?q=secretword&wiki_pages=1')
check 'r2 search: Secret not found', b.include?('id="search-results"') || b.include?('nodata') ? b !~ /Wiki: Secret/ : false, b[0, 200]
b = body_of(unr, '/projects/acme/search?q=secretword&wiki_pages=1')
check 'unr search: Secret found', b =~ /Wiki: Secret/, b.scan(/<dl id="search-results".*?<\/dl>/m).first.to_s[0, 300]
b = body_of(r2, '/search?q=secretword&wiki_pages=1')
check 'r2 global search: Secret not found', b !~ /Wiki: Secret/
check 'r2 search: Hub found', body_of(r2, '/projects/acme/search?q=hubword&wiki_pages=1') =~ /Wiki: Hub/
b = body_of(r2, '/projects/acme/activity?show_wiki_edits=1')
check 'r2 activity: Hub edit shown, Secret edit not', b.include?('Wiki edit: Hub') && !b.include?('Wiki edit: Secret'), b.scan(/Wiki edit: [^<(]+/).uniq.inspect
check 'unr activity: Secret edit shown', body_of(unr, '/projects/acme/activity?show_wiki_edits=1').include?('Wiki edit: Secret')
r = api(r2, :get, "/projects/acme/activity.atom?show_wiki_edits=1&key=#{r2.atom_key}")
check 'r2 Atom: no Secret', r.status == 200 && r.body.include?('Hub') && !r.body.include?('Secret ('), r.status
r = get(r2, '/wiki_pages/auto_complete?project_id=acme&q=a')
names = JSON.parse(r.body).map {|h| h['value']} rescue []
check 'r2 autocomplete: no hidden pages', names.any? && names.none? {|n| %w(Secret Secret_child Listed Sidebar Temp Wiki).include?(n)}, names.inspect
r = get(unr, '/wiki_pages/auto_complete?project_id=acme&q=Secret')
check 'unr autocomplete: Secret offered', (JSON.parse(r.body).map {|h| h['value']} rescue []).include?('Secret')

# ---------------------------------------------------------------- attachments, watchers
check 'r2 attachment of Secret refused', [403, 404].include?(get(r2, "/attachments/#{secret_att.id}").status)
check 'r2 download of Secret attachment refused', [403, 404].include?(get(r2, "/attachments/download/#{secret_att.id}").status)
check 'r2 attachment of Hub 200', get(r2, "/attachments/#{hub_att.id}").status == 200
check 'r2 edit attachments of Secret refused', [403, 404].include?(get(r2, "/attachments/wiki_pages/#{secret.id}/edit").status)
check 'unr edit attachments of Secret 200', get(unr, "/attachments/wiki_pages/#{secret.id}/edit").status == 200, get(unr, "/attachments/wiki_pages/#{secret.id}/edit").status
check 'r2 download all attachments of Secret refused', [403, 404].include?(get(r2, "/attachments/wiki_pages/#{secret.id}/download").status)
s(r2).post '/watchers/watch', params: {object_type: 'wiki_page', object_id: secret.id}
check 'r2 watch Secret refused', [403, 404].include?(s(r2).response.status) && !secret.reload.watched_by?(r2), s(r2).response.status

# ---------------------------------------------------------------- mail
User.current = admin
wiki.add_watcher(r2)
secret.add_watcher(r2)
hub.add_watcher(r2)
secret.add_watcher(unr)
ActionMailer::Base.deliveries.clear
c = secret.reload.content
c.text = 'Secret page secretword, version 3'
c.author = admin
c.save!
to_r2 = ActionMailer::Base.deliveries.select {|m| Array(m.to).include?(r2.mail) || Array(m.bcc).include?(r2.mail)}
check 'mail: r2 (watching wiki and page) gets nothing about Secret', to_r2.empty?, to_r2.map(&:subject).inspect
check 'mail: unr (watching Secret) gets the update', ActionMailer::Base.deliveries.any? {|m| (Array(m.to) + Array(m.bcc)).include?(unr.mail)}, ActionMailer::Base.deliveries.map(&:to).inspect
ActionMailer::Base.deliveries.clear
c = hub.reload.content
c.text = c.text + "\n\nmore"
c.author = admin
c.save!
to_r2 = ActionMailer::Base.deliveries.select {|m| Array(m.to).include?(r2.mail) || Array(m.bcc).include?(r2.mail)}
check 'mail: r2 gets the update of Hub', to_r2.any?, ActionMailer::Base.deliveries.map(&:to).inspect
ActionMailer::Base.deliveries.clear
page(wiki, 'New_secret_child', 'new hidden', secret)
to_r2 = ActionMailer::Base.deliveries.select {|m| Array(m.to).include?(r2.mail) || Array(m.bcc).include?(r2.mail)}
check 'mail: r2 (watching wiki) gets nothing about a new hidden page', to_r2.empty?

# ---------------------------------------------------------------- rendering: links, macros, sidebar, breadcrumb
b = body_of(r2, '/projects/acme/wiki/Hub')
check 'r2 Hub: no link to Secret', b !~ %r{href="/projects/acme/wiki/Secret"}
check 'r2 Hub: [[Secret]] as plain text, no red link', b.include?('Link Secret and Hidden label') && b !~ /wiki-page new/, b[/Link .{0,200}/m]
check 'r2 Hub: link to Drafts kept', b.include?('href="/projects/acme/wiki/Drafts"')
check 'r2 Hub: include of Secret not shown', !b.include?('secretword')
check 'r2 Hub: include and child_pages of Secret say Page not found', b.scan('Page not found').size >= 2, b.scan('Page not found').size
check 'r2 Hub: recent_pages without hidden pages', b !~ %r{<a href="/projects/acme/wiki/(Secret|Listed|Temp|Sidebar)"}
check 'r2 Hub: child_pages lists Child', b.include?('href="/projects/acme/wiki/Child"')
check 'r2 Hub: hidden Sidebar page not shown', !b.include?('sidebarword')
check 'unr Hub: Sidebar shown and Secret linked', (bu = body_of(unr, '/projects/acme/wiki/Hub')).include?('sidebarword') && bu.include?('href="/projects/acme/wiki/Secret"')
check 'unr Hub: include of Secret shown', bu.include?('secretword')
b = body_of(r1, '/projects/acme/wiki/Listed')
check 'r1 Listed: breadcrumb without hidden Secret', b !~ %r{href="/projects/acme/wiki/Secret"}, b[/breadcrumb.{0,300}/m]
b = body_of(r2, "/issues/#{issue.id}")
check 'r2 issue: [[Secret]] plain, [[Hub]] linked', b !~ %r{href="/projects/acme/wiki/Secret"} && b.include?('href="/projects/acme/wiki/Hub"')
b = body_of(r2, '/projects/other/wiki/Other')
check 'r2 other wiki: link to acme:Secret plain, include refused', b !~ %r{href="/projects/acme/wiki/Secret"} && !b.include?('secretword') && b.include?('href="/projects/acme/wiki/Hub"')

# ---------------------------------------------------------------- GUI
b = body_of(mgr, '/projects/acme/settings')
check 'tab shown to Edit project holder', b.include?('Wiki Page Access')
check 'tab hidden from members without Edit project', !body_of(unr, '/projects/acme/settings').include?('Wiki Page Access')
check 'tab hidden without Wiki module', !body_of(mgr, '/projects/nowiki/settings').include?('Wiki Page Access')
check 'controller 404 without Wiki module', get(mgr, '/projects/nowiki/wiki_page_access_restrictions/new').status == 404
check 'controller 403 without Edit project', get(unr, '/projects/acme/wiki_page_access_restrictions/new').status == 403
b = body_of(mgr, '/projects/acme/settings?tab=wiki_page_access')
check 'tab lists restricted users and history', b.include?('Rone Test') && b.include?('Rtwo Test') && b.include?('History')
check 'tab: pages are links, one per line', b.include?('href="/projects/acme/wiki/Hub"') && b =~ %r{</a>.{0,80}<br}m
check 'tab shows + child pages', b.include?('+ child pages')
b = body_of(mgr, '/projects/acme/wiki_page_access_restrictions/new')
opts = b.scan(/<option value="(\d+)">/).flatten.map(&:to_i)
check 'picker: candidates only', opts.include?(cand.id) && opts.include?(unr.id) && !opts.include?(mgr.id) && !opts.include?(admin.id) && !opts.include?(r1.id), opts.inspect
check 'form: tree and helpers', b.include?('rwpa-tick-all') && b.include?("pages[#{hub.id}]")
s(mgr).post '/projects/acme/wiki_page_access_restrictions', params: {principal_id: cand.id}
check 'empty list refused', s(mgr).response.status == 200 && s(mgr).response.body.include?('Select at least one page') && !WikiPageAccessRestriction.exists?(principal_id: cand.id)
s(mgr).post '/projects/acme/wiki_page_access_restrictions', params: {principal_id: cand.id, pages: {hub.id => 1}, children: {hub.id => 1}}
rc = WikiPageAccessRestriction.find_by(principal_id: cand.id)
check 'restriction created', rc && rc.pages.map {|p| [p.wiki_page_id, p.include_children]} == [[hub.id, true]], rc&.pages.inspect
check 'creation recorded', WikiPageAccessChange.where(principal_id: cand.id, action: 'created').exists?
Access.reset!
check 'cand now restricted', !secret.visible?(cand) && grand.visible?(cand)
s(mgr).post '/projects/acme/wiki_page_access_restrictions', params: {principal_id: admin.id, pages: {hub.id => 1}}
check 'non-candidate refused', !WikiPageAccessRestriction.exists?(principal_id: admin.id)
s(mgr).patch "/projects/acme/wiki_page_access_restrictions/#{rc.id}", params: {pages: {drafts.id => 1}}
check 'restriction edited', rc.reload.pages.map {|p| [p.wiki_page_id, p.include_children]} == [[drafts.id, false]]
ch = WikiPageAccessChange.where(principal_id: cand.id, action: 'updated').last
check 'edit recorded with before and after', ch && ch.before_pages.first['title'] == 'Hub' && ch.after_pages.first['title'] == 'Drafts'
check 'edit form 200', get(mgr, "/projects/acme/wiki_page_access_restrictions/#{rc.id}/edit").status == 200
b = body_of(mgr, '/projects/acme/wiki/index')
check 'lock icon on Index by title for manager', b.include?('rwpa-lock') && b.include?('Restricted Users with access')
check 'no lock icon for others', !body_of(unr, '/projects/acme/wiki/index').include?('rwpa-lock')
b = body_of(mgr, '/projects/acme/wiki/Hub')
check 'sidebar line on a page for manager', b.include?('Restricted Users with access: Rtwo Test')
s(mgr).delete "/projects/acme/wiki_page_access_restrictions/#{rc.id}"
check 'restriction removed and recorded', !WikiPageAccessRestriction.exists?(rc.id) && WikiPageAccessChange.where(principal_id: cand.id, action: 'removed').exists?
Access.reset!
check 'cand sees all again', secret.visible?(cand)

# ---------------------------------------------------------------- lifecycle
User.current = admin
temp.destroy
Access.reset!
re = WikiPageAccessRestriction.find_by(principal_id: remp.id)
check 'page deleted: restriction kept with no pages', re && re.pages.empty?
check 'page deleted: user sees no pages', [hub, secret, drafts].none? {|p| p.visible?(remp)}
check 'page deleted: recorded', WikiPageAccessChange.where(principal_id: remp.id, action: 'page_deleted').exists?
check 'empty list flagged in the tab', body_of(mgr, '/projects/acme/settings?tab=wiki_page_access').include?('No pages left')
api_index = api(remp, :get, '/projects/acme/wiki/index.json')
check 'empty list: API index empty', (JSON.parse(api_index.body)['wiki_pages'] rescue nil) == []

Member.find_by(user_id: remp.id, project_id: acme.id).destroy
check 'member left: restriction deleted', !WikiPageAccessRestriction.exists?(principal_id: remp.id)
check 'member left: recorded', WikiPageAccessChange.where(principal_id: remp.id, action: 'member_left').exists?

m = Member.find_by(user_id: r1.id, project_id: acme.id)
m.role_ids = [reader.id, manager.id]
m.save!
check 'gains Edit project: restriction deleted', !WikiPageAccessRestriction.exists?(principal_id: r1.id, project_id: acme.id)
check 'gains Edit project: recorded', WikiPageAccessChange.where(principal_id: r1.id, action: 'now_edit_project').exists?
m.role_ids = [reader.id]
m.save!
restrict(acme, r1, drafts.id => false, listed.id => true)

reader.add_permission!(:edit_project)
check 'role gains Edit project: restrictions deleted', WikiPageAccessRestriction.where(project_id: acme.id).none?
reader.remove_permission!(:edit_project)
restrict(acme, r1, drafts.id => false, listed.id => true)
restrict(acme, r2, hub.id => true, drafts.id => true)

r1.reload.update!(admin: true)
check 'becomes administrator: restriction deleted', !WikiPageAccessRestriction.exists?(principal_id: r1.id)
r1.update!(admin: false)
restrict(acme, r1, drafts.id => false, listed.id => true)

acme.enabled_module_names = %w(issue_tracking)
acme.save!
check 'Wiki module off: restrictions kept', WikiPageAccessRestriction.where(project_id: acme.id).count == 2
acme.enabled_module_names = %w(issue_tracking wiki)
acme.save!
Access.reset!
check 'Wiki module on again: restriction applies', !secret.reload.visible?(r2) && hub.visible?(r2)

copy = Project.new(name: 'Acme copy', identifier: 'acmecopy')
copy.copy(acme)
copy.save!
check 'project copied: wiki and members copied', copy.wiki && copy.wiki.pages.count > 3 && copy.members.count > 2
check 'project copied: no restrictions copied', WikiPageAccessRestriction.where(project_id: copy.id).none?
Access.reset!
check 'copy: r2 sees the copied Secret', copy.wiki.find_page('Secret').visible?(r2)

check 'admin still sees Secret', secret.visible?(admin) && get(admin, '/projects/acme/wiki/Secret').status == 200

doomed = mkuser('doomed', acme => reader)
restrict(acme, doomed, drafts.id => false)
doomed.destroy
check 'user deleted: restriction deleted', !WikiPageAccessRestriction.exists?(principal_id: doomed.id)

copy.destroy
gone = mkproject('gone')
gone.reload
gu = mkuser('gu', gone => reader)
restrict(gone, gu, page(gone.wiki, 'G', 'g').id => false)
gone.destroy
check 'project deleted: its restrictions and history deleted', WikiPageAccessRestriction.where(project_id: gone.id).none? && WikiPageAccessChange.where(project_id: gone.id).none?

# ---------------------------------------------------------------- other plugin, if mounted
if Redmine::Plugin.installed?(:redmine_project_text_format)
  check 'with redmine_project_text_format: Hub renders for r2', get(r2, '/projects/acme/wiki/Hub').status == 200
end

puts
puts "#{$pass} passed, #{$fail} failed"
exit($fail.zero? ? 0 : 1)
