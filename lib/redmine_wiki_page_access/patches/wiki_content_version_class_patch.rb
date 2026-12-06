# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Activity and its Atom feed: edits of hidden pages are left out.
    module WikiContentVersionClassPatch
      def find_events(event_type, user, from, to, options)
        condition = event_type.to_s == 'wiki_edits' && RedmineWikiPageAccess::Access.sql_condition(user)
        return super unless condition

        where(condition).scoping { super }
      end
    end
  end
end
