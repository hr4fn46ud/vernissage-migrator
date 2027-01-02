# Changelog

## 1.0.1

### Fixed

- An option without its value at the end of the command line, such as `--user`, caused an endless loop. It now reports an error.
- `HASHTAG_MAP` also replaced the beginning of longer hashtags: `#photo=#foto` changed `#photography` to `#fotography`. Only whole hashtags are replaced now.
- An export that failed while fetching statuses, following or followers did not show the HTTP status. It now prints the same diagnosis as a failed profile request, and `--debug` covers these requests too.
- The README called `gallery.html` self-contained. It needs `gallery_data.js` and `photos/` next to it.

## 1.0

Checked against the source code of VernissageServer 1.20, 1.43 and 1.46.

### Fixed

- **Photo metadata was lost on import.** Description (alt text), EXIF, coordinates and license were sent with the upload, where the server ignores them. They are now set through the attachment endpoint, including blurhash, location, film, scanner, chemistry, software and flash. A post is not published if its metadata is rejected.
- **`--local` published followers-only posts to everyone.** They now keep their visibility.
- **The profile update deleted custom profile fields** of the target account and reset follower approval and search engine settings.
- License IDs differ between instances. Licenses, categories and locations are now matched by content.
- Content warning and category of a post were not imported.
- Following and follower lists were incomplete beyond 20 entries.
- The import gave up on a post when the rate limit had 10 seconds or less left.
- A token of another account could export public posts only, or publish to the wrong account. Both are now refused.
- A failed login (two-factor authentication, blocked account, server error) started a registration with a made-up email address. Registration now requires an unknown account and `--email`.
- An import into a second instance skipped everything already imported into the first one. The resume file is now kept per target; an existing `.imported_ids` is assigned to the first target used.
- A failed or incomplete import reported success. It now returns an error, and an expired token stops the run.
- An incomplete export directory emptied the target profile.
- `cors` reported no error when the configuration could not be written.

### Added

- `full` accepts `--local`.
- Photos are uploaded with `useOriginalImage`, so servers from 1.45 do not compress them again.
- `--debug` prints API responses for all requests after login.
- Integration tests against a mock server, run on Linux and macOS.

### Upgrade note

Posts imported with an earlier version are not repaired. Missing descriptions and photo details have to be added on the target instance, or the posts deleted there and imported again after removing the resume file.
