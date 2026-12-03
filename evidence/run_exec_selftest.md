[2026-12-03T09:10:57.411Z] selftest start node=selftest-1
[2026-12-03T09:11:07.251Z]   node=selftest-1 health check OK (GET /readyz 200)
[2026-12-03T09:11:14.803Z]   node=selftest-1 drained (process stopped, weight 0)
[2026-12-03T09:11:15.497Z]   node=selftest-1 image -> v1.2.4
[2026-12-03T09:11:20.692Z]   node=selftest-1 re-attached (process up, weight 1)
[2026-12-03T09:11:23.335Z]   node=selftest-1 health check OK (GET /readyz 200)
[2026-12-03T09:11:34.739Z] selftest final probe /readyz=200 / -> {"service": "member-space-demo", "version": "v1.2.4"}
[2026-12-03T09:11:35.278Z] selftest PASS: real process drained -> switched -> restarted -> healthy on new image
