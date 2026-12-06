# frozen_string_literal: true

module RedmineWikiPageAccess
  # View hooks: on a wiki page, Edit project holders see which restricted
  # users can see it (GUI item 5).
  class Hooks < Redmine::Hook::ViewListener
    render_on :view_wiki_show_sidebar_bottom, :partial => 'wiki_page_access/sidebar'
  end
end
