# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Search: hidden pages are never found.
    module WikiPageClassPatch
      def search_scope(user, projects, options = {})
        scope = super
        condition = RedmineWikiPageAccess::Access.sql_condition(user)
        condition ? scope.where(condition) : scope
      end
    end
  end
end
