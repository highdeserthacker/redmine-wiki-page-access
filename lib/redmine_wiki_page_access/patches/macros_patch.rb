# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Macros: {{include}} and {{child_pages}} of a hidden page give "Page not
    # found"; {{child_pages}} and {{recent_pages}} leave hidden pages
    # out (child pages through render_page_hierarchy).
    module MacrosPatch
      def macro_include(obj, args)
        page = Wiki.find_page(args.first.to_s, :project => current_project(obj))
        raise ::I18n.t(:error_page_not_found) if page && !page.visible?

        super
      end

      def macro_child_pages(obj, args)
        names, = extract_macro_options(args.dup, :parent, :depth)
        page =
          if names.size > 0
            Wiki.find_page(names.first.to_s, :project => @project)
          elsif obj.is_a?(WikiContent) || obj.is_a?(WikiContentVersion)
            obj.page
          end
        raise ::I18n.t(:error_page_not_found) if page && !page.visible?

        super
      end

      def macro_recent_pages(obj, args)
        condition = RedmineWikiPageAccess::Access.sql_condition(User.current)
        return super unless condition

        WikiPage.where(condition).scoping { super }
      end
    end
  end
end
