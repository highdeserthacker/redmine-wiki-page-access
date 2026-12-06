# frozen_string_literal: true

# Redmine Plugin - Wiki Page Access
#
# Restricts a user's wiki access, within a project, to listed pages (each
# optionally with its child pages). Set by anyone with Edit project, in the
# project's Settings, tab "Wiki Page Access". It only narrows: the user's
# roles still decide what they may do at all. See README.md.
# Loaded by Redmine's plugin loader inside config.to_prepare.

Redmine::Plugin.register :redmine_wiki_page_access do
  name 'Wiki Page Access'
  author 'HighDesertHacker'
  description 'Restricts selected users to selected wiki pages (optionally with their child pages) in a project.'
  version '1.0.0'
  url 'https://github.com/highdeserthacker/redmine-wiki-page-access'
  requires_redmine version_or_higher: '6.1.0'
end

RedmineWikiPageAccess.apply_patches
