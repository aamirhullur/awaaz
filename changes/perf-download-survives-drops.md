### Fixed

- Downloading the speech model over a bad connection finishes on its own. It used to stop and wait for Retry after the fourth drop, however far it had got; now it goes on as long as each try gets further, also when the network is gone for a few seconds. A connection that goes silent is noticed after 30 seconds instead of 60.
