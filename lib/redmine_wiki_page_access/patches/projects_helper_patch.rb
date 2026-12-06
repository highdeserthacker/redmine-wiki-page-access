# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Project Settings: the tab "Wiki Page Access", for Edit project holders,
    # only when the Wiki module is on.
    module ProjectsHelperPatch
      def project_settings_tabs
        tabs = super
        if RedmineWikiPageAccess::Access.manager?(User.current, @project) && @project.wiki
          tabs << {:name => 'wiki_page_access', :action => :edit_project, :module => :wiki,
                   :partial => 'wiki_page_access/settings', :label => :rwpa_label_tab}
        end
        tabs
      end
    end
  end
end
