# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    module ProjectPatch
      def self.prepended(base)
        base.class_eval do
          after_destroy {|project| RedmineWikiPageAccess::Lifecycle.project_destroyed(project)}
        end
      end
    end
  end
end
