# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # A restricted user can't delete the whole wiki (it holds pages they can't
    # see), even with Manage wiki.
    module WikisControllerPatch
      def self.prepended(base)
        base.class_eval do
          before_action :rwpa_check_restricted, :only => [:destroy]
        end
      end

      private

      def rwpa_check_restricted
        render_403 if RedmineWikiPageAccess::Access.restricted?(User.current, @project)
      end
    end
  end
end
