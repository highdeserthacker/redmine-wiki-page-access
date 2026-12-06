# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # The wiki's Sidebar page is shown only if the user may see it.
    module WikiPatch
      def sidebar
        page = super
        page && page.visible? ? page : nil
      end
    end
  end
end
