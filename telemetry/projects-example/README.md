# Example: a private repository for your projects

```
dashboards/<project>/*.json   Grafana pulls these with Git Sync, repository path `dashboards/`
scrape/<project>/*.yml        mirrored to prometheus/projects/<repository>.<project>.<file>.yml on the Pi
```

The two are apart because Git Sync reads what is under its path as Grafana resources. See "Private dashboards and collectors" in [the stack's README](../README.md). Git Sync has not been tried with this layout.
