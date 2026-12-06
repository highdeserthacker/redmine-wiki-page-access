# Changelog

## 1.0.0 (2026-12-06)

First release, for Redmine 6.1.x.

- Per-Project restriction of selected users to selected wiki pages, each optionally with its child pages (live page tree), set in Project Settings, tab "Wiki Page Access", by Edit project holders.
- Enforced in every wiki action and the REST API (404 for hidden pages), page lists and exports, search, activity and Atom, autocomplete, wiki links and macros, breadcrumbs, the wiki sidebar, attachments, watchers and notification mails.
- New pages only under a page listed with child pages; moves kept within the user's pages and wiki; pages with child pages and the whole wiki can't be deleted by a restricted user.
- Change history; lock icon on Index by title and sidebar note for Edit project holders.
- Restrictions follow Redmine: deleted pages, users leaving the Project, gaining Edit project or becoming administrators, deleted users and Projects.
- Startup self-check of every patch, of the Redmine code it copies, and of its own tables.
- Sandbox test: `test/sandbox_test.rb`.
