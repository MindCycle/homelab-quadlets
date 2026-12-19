# Incidents and what changed

Short write-ups of things that went wrong in the lab, how they were found and what changed.
Dates are to the month.

## 1. Every container lost the internet

**December 2026.** Several services failed at once with connection timeouts: mail sync
stopped, an external API timed out, scheduled fetches failed. Pages served from the lab still worked,
so it looked like an outage somewhere else.

**Found by** checking the routing table *inside* the rootless network namespace, which is not
the host's:

```sh
podman unshare --rootless-netns ip route
```

It had the uplink address but **no default route**. The host had two active uplinks (ethernet
and Wi-Fi) on the same subnet, and the subnet route existed only for Wi-Fi. pasta, which builds
the rootless namespace's network, takes the default route of the interface it uses; that
interface (ethernet) had no subnet route on the host, so the namespace got no default route.

**Fix:** a default route added inside the namespace brought everything back immediately. That
route disappears whenever the namespace is recreated (reboot, or every container stopped), so
the lasting fix is on the host: one uplink, or a correct subnet route for both, or explicit
pasta options in `containers.conf`.

**What changed:** "check the rootless namespace's routes" is now the first step when containers
lose the network but the host doesn't.

## 2. A restarted container that stayed stopped

**November 2026.** After a config change, SearXNG was restarted with `podman restart`. The
container and its systemd unit fell out of step, and the service ended up stopped with nothing
bringing it back, because systemd hadn't been the one to stop or start it.

**Fix and lesson:** for Quadlet containers, systemd owns the lifecycle. Use
`systemctl --user restart searxng.service`, never `podman restart` or `podman stop`, so the
unit state and the container agree.

## 3. Broken commits paused deploys

**November 2026.** The own app deploys itself: a timer checks the deploy branch every 15
minutes, builds the image on the machine and restarts the service. Two merges that didn't build
(a type error, then a route file the framework rejected) paused deploys until fixed, and one
build ran out of memory partway through.

**What changed:**
- a check that runs before every merge (typecheck, lint and the tests affected by the change),
  so a commit that won't build doesn't reach the deploy branch;
- a nightly timer that runs the full test suite against the *deployed* image and sends a push
  notification on failure;
- the build's memory limit raised to 8 GB.

## 4. Marked for auto-update, never updated

**December 2026, found while writing this.** 24 units carry `AutoUpdate=registry`, so they
looked self-updating. But `AutoUpdate=` is only a label: something has to run
`podman auto-update`, normally `podman-auto-update.timer`, and that timer was never enabled.
Those images only changed when someone pulled them by hand.

**Lesson:** an auto-update policy needs three parts, and the reference stack tests all three:
1. the label (`AutoUpdate=registry`) on a unit that follows a tag;
2. something that runs `podman auto-update` (the timer);
3. a way to tell a bad update from a good one: `Notify=healthy` so a start only counts once
   the health check passes, and `HealthOnFailure=kill` so an unhealthy new image fails fast.
   Then `podman auto-update` rolls back to the previous image ([tests/rollback.sh](../tests/rollback.sh)).
