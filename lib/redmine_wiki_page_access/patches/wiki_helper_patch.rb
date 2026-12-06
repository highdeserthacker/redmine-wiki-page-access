# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    module WikiHelperPatch
      # Parent page selects (edit, rename): only pages the user can see.
      def wiki_page_options_for_select(pages, selected = nil, parent = nil, level = 0)
        if level == 0 && parent.nil? && !pages.is_a?(Hash) && pages.any?
          allowed = RedmineWikiPageAccess::Access.allowed_ids(User.current, pages.first.wiki_id)
          if allowed
            shown = pages.select {|p| allowed.include?(p.id)}
            ids = shown.map(&:id)
            pages = shown.group_by {|p| ids.include?(p.parent_id) ? p.parent : nil}
          end
        end
        super
      end

      # Rename: a restricted user can't move a page to another project's wiki.
      def wiki_page_wiki_options_for_select(page)
        return super unless RedmineWikiPageAccess::Access.restricted?(User.current, page.project)

        project_tree_options_for_select([page.project], :selected => page.project) do |project|
          {:value => project.wiki.id, :selected => true}
        end
      end

      # Breadcrumb: hidden ancestors are left out.
      def wiki_page_breadcrumb(page)
        allowed = RedmineWikiPageAccess::Access.allowed_ids(User.current, page.wiki_id)
        return super if allowed.nil?

        breadcrumb(
          page.ancestors.reverse.select {|parent| allowed.include?(parent.id)}.collect do |parent|
            link_to(
              h(parent.pretty_title),
              {:controller => 'wiki', :action => 'show',
               :id => parent.title, :project_id => parent.project,
               :version => nil}
            )
          end
        )
      end
    end
  end
end
