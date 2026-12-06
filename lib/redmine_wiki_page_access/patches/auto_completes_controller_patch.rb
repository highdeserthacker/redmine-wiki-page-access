# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Page-name autocomplete in the editor: hidden pages are not offered.
    module AutoCompletesControllerPatch
      def wiki_pages
        condition = RedmineWikiPageAccess::Access.sql_condition(User.current)
        return super unless condition

        WikiPage.where(condition).scoping(:all_queries => true) { super }
      end

      private

      def format_wiki_pages_json(wiki_pages)
        super(wiki_pages.select(&:visible?))
      end
    end
  end
end
