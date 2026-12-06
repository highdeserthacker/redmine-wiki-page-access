# frozen_string_literal: true

require 'cgi/escape'

module RedmineWikiPageAccess
  module Patches
    module ApplicationHelperPatch
      WIKI_LINK_RE = /(!)?(\[\[([^\n\|]+?)(\|([^\n\|]+?))?\]\])/

      # Wiki links [[...]] in any text: a link to a page the user can't see
      # becomes its plain text, never a link and never a red "new
      # page" link. Resolved as core does; the rest is left to core.
      def parse_wiki_links(text, project, obj, attr, only_path, options)
        if RedmineWikiPageAccess::Access.restricted_anywhere?(User.current)
          text.gsub!(WIKI_LINK_RE) do |all|
            esc, page, title = $1, $3, $5
            next all if esc

            label = rwpa_hidden_link_label(page, title, project)
            label || all
          end
        end
        super
      end

      # Page lists (Index by title, {{child_pages}}, export): hidden pages
      # are left out, pages under a hidden parent move up to the list's top.
      # On Index by title, Edit project holders see a lock on pages that
      # restricted users can see.
      def render_page_hierarchy(pages, node = nil, options = {})
        return super if options[:rwpa_done]

        options = options.merge(:rwpa_done => true)
        pages = rwpa_filter_hierarchy(pages, node)
        html = super(pages, node, options)
        rwpa_add_locks(html, pages)
      end

      private

      def rwpa_hidden_link_label(page, title, project)
        page = CGI.unescapeHTML(page)
        return nil if page.start_with?('#')

        link_project = project
        if page =~ /^([^\:]+)\:(.*)$/
          identifier, page = $1, $2
          link_project = Project.find_by_identifier(identifier) || Project.find_by_name(identifier)
        end
        return nil if page.blank? || link_project.nil? || link_project.wiki.nil?
        return nil unless User.current.allowed_to?(:view_wiki_pages, link_project)

        page = $1 if page =~ /^(.+?)\#(.+)$/
        wiki_page = link_project.wiki.find_page(page)
        return nil if wiki_page.nil? || RedmineWikiPageAccess::Access.page_visible?(User.current, wiki_page)

        title.present? ? title.html_safe : h(page)
      end

      def rwpa_filter_hierarchy(pages, node)
        all = pages.values.flatten
        return pages if all.empty?

        allowed = RedmineWikiPageAccess::Access.allowed_ids(User.current, all.first.wiki_id)
        return pages if allowed.nil?

        shown = all.select {|p| allowed.include?(p.id)}
        ids = shown.map(&:id)
        # the list's own top page (node) keeps its place; never its own parent
        shown.group_by {|p| ids.include?(p.parent_id) || p.id == node ? p.parent_id : node}
      end

      def rwpa_add_locks(html, pages)
        return html unless controller.controller_name == 'wiki' && controller.action_name == 'index'

        all = pages.values.flatten
        project = all.first&.project
        return html unless project && RedmineWikiPageAccess::Access.manager?(User.current, project)

        users = RedmineWikiPageAccess::Access.users_by_page(project.wiki)
        return html if users.empty?

        html = html.to_str.dup
        all.each do |page|
          names = users[page.id]
          next if names.blank?

          href = ERB::Util.h(url_for(:controller => 'wiki', :action => 'show',
                                     :project_id => page.project, :id => page.title, :version => nil))
          lock = content_tag('span', sprite_icon('lock', :icon_only => true), :class => 'icon-only icon-lock rwpa-lock',
                                         :title => l(:rwpa_label_users_with_access, :users => names.join(', ')))
          html.sub!(%r{(<a [^>]*href="#{Regexp.escape(href)}"[^>]*>.*?</a>)}m) { "#{$1} #{lock}" }
        end
        html.html_safe
      end
    end
  end
end
