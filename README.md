# Redmine Plugin - Wiki Page Access

Redmine's wiki permissions apply to a whole Project: a member who can view the wiki sees every page of it. This plugin lets a Project restrict selected users to selected wiki pages, each optionally with its child pages. A restricted user sees only those pages, everywhere in Redmine. Everyone else is unaffected.

It was written for users such as automated agents with their own Redmine account and API key, which should read or write only a few pages of a Project's wiki, but it works the same for any user.

## Key Features

- Restrict a user, per Project, to a list of wiki pages, each optionally "and child pages". Child pages follow the live page tree: a page created or moved under such a page is covered at once, and one moved out of it is no longer covered.
- Allow list only: a restricted user sees nothing but the listed pages. Pages added later elsewhere stay hidden until someone adds them, so a mistake gives too little access, never too much.
- Only narrows, never grants: the user's roles still decide what they may do (view, edit, rename, delete, history, export, and so on); the restriction limits those actions to the listed pages.
- A hidden page behaves as if it didn't exist, for the restricted user:
  - every wiki action and the REST API answer 404 for it, including old titles that redirect after a rename;
  - it is missing from Index by title, Index by date, the whole-wiki HTML and PDF exports, search, activity and its Atom feed, page-name autocomplete, parent page lists, breadcrumbs, and the wiki sidebar;
  - links to it (`[[Page]]`) in any text show as plain text, never as a link or a "new page" link; `{{include}}` and `{{child_pages}}` of it give "Page not found"; `{{recent_pages}}` and `{{child_pages}}` leave it out;
  - its attachments can't be viewed or downloaded, and the user can't watch it;
  - no notification mail about it reaches the user, whether they watch the page, the whole wiki, or are mentioned.
- New pages and moves keep the restricted user inside their pages: they can add a page only under a page listed "and child pages", can't move a page under one they can't see or out of their pages, can't move it to another Project's wiki, and can delete only pages without child pages. They can't delete the whole wiki.
- Set in Project Settings, tab **Wiki Page Access**, by anyone with the Edit project permission: a list of restricted users, a form with the wiki's page tree, and the history of every change (who, when, before and after).
- On Index by title, users with Edit project see a lock on each page some restricted users can see; on a page, the sidebar names them.
- Keeps itself in step with Redmine: a deleted page leaves every list; a user who leaves the Project loses their restriction; a user who gains Edit project or becomes an administrator loses it too (they could lift it anyway). Each of these is recorded in the history.

## Limitations & Caveats

- **Intended roles:** a restricted user's roles are meant to give View wiki pages and Edit wiki pages only. Other wiki permissions (history, rename, delete, protect, export, Manage wiki) are still kept to the listed pages, with some extra limits: a restricted user can delete only pages without child pages, and can't delete the whole wiki. But they aren't the intended use.
- **Administrators** can't be restricted: Redmine gives them every permission.
- **Users with Edit project** can't be restricted: they could remove the restriction themselves. A restricted user who later gains Edit project loses the restriction automatically.
- **Users only**, not groups, in this version.
- **Anonymous and non-member access** on public Projects can't be restricted: the restriction is per user, and those aren't users of the Project.
- **Without the plugin, nothing is restricted.** If the plugin is removed, or fails to load after a Redmine upgrade, every restricted user sees the whole wiki again. Rerun the test (below) before upgrading Redmine, and check the log at startup: the plugin logs an error for any part of it that is not in place, including its own tables if its migration has not run.
- **Page titles can show through name collisions:** creating or renaming a page to the title of a hidden page fails with "Title has already been taken", as in core Redmine.
- **An empty list** (all of a user's pages deleted) means the user sees no wiki pages; the restriction stays, flagged in the tab, until someone edits or removes it.
- **Copying a Project** doesn't copy its restrictions.
- If the Wiki module is turned off, the tab disappears and restrictions are kept; they apply again when it is turned back on.

## How It Works

The plugin stores, per Project and user, a list of page ids, each with an "and child pages" flag, so renaming pages changes nothing. It patches Redmine's wiki page visibility check (`WikiPage#visible?`), which Redmine itself uses for attachments, watchers and notification mails, and adds the same check wherever Redmine decides wiki access per Project only: the wiki controller and its REST API, page lists, search, activity, autocomplete, wiki links and macros, and the wiki sidebar. Each check is "Redmine allows it, and the plugin allows it".

Two Redmine views (`wiki/index.api.rsb`, `wiki/show.api.rsb`, so a hidden parent page isn't named) and one method (`WikiController#export`) are copied rather than wrapped. At startup the plugin checks that their Redmine originals are unchanged and that every patch is in place, and logs an error for anything that isn't.

## System Requirements

- Redmine 6.1 or later (tested on 6.1.6). Redmine 7.x is not yet tested.
- Any database Redmine supports.

## Installation

1. Back up your database.
2. Put it in `<redmine>/plugins/redmine_wiki_page_access`. The folder must have that name (the plugin id), not the repository's:

       git clone https://github.com/highdeserthacker/redmine-wiki-page-access.git plugins/redmine_wiki_page_access

3. Run `bundle exec rake redmine:plugins:migrate RAILS_ENV=production`. In the official Docker image, set `REDMINE_PLUGINS_MIGRATE=1` and the entrypoint runs it on start.
4. Restart Redmine.
5. Check the log for lines starting `[redmine_wiki_page_access]`: there should be none.

## User Guide

In a Project, go to Settings, tab **Wiki Page Access** (shown to users with the Edit project permission, when the Wiki module is on).

- **Add a Restricted User:** pick a user (members whose roles include View wiki pages, who aren't administrators and don't have Edit project), then tick the pages they may see. Ticking a page also ticks "and child pages"; untick it to give that page alone. A page covered by a ticked parent "and child pages" is greyed out. **Select All** selects every page, each without "and child pages", so you can untick the few to hide; **Select All Plus Children** gives the whole wiki as it is now and every page added under it later.
- **Edit** changes the pages; **Delete** removes the restriction, and the user sees the whole wiki again.
- The **History** below the list shows every change, including those Redmine made (a page deleted, a user who left the Project).

## Testing

`test/sandbox_test.rb` checks every path above for restricted, unrestricted and administrator users, through the web pages and the REST API. It needs a throwaway Redmine with its own SQLite database, and refuses to run on any other database. With the official Docker image:

    docker run --rm --network none -e REDMINE_PLUGINS_MIGRATE=1 \
      -v <plugin folder>:/usr/src/redmine/plugins/redmine_wiki_page_access:ro \
      redmine:6.1 \
      rails runner -e production /usr/src/redmine/plugins/redmine_wiki_page_access/test/sandbox_test.rb

Mount your other plugins too, to test them together. It ends with "N passed, 0 failed".

## Uninstalling

Removing the plugin lifts every restriction (see Limitations). Then:

    bundle exec rake redmine:plugins:migrate NAME=redmine_wiki_page_access VERSION=0 RAILS_ENV=production

Remove the folder, and restart Redmine.

## License

GPL v2 or later, consistent with Redmine.
