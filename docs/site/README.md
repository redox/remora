# Remora website

The website and its documentation are built with Python 3 and Node.js. The build copies Remora’s app
icon and glyph, renders static HTML, validates local links and anchors, and writes the search index.

Search uses [Docspot](https://github.com/francoischalifour/docspot) with a MiniSearch index built in
the browser from `assets/search.json`, so it needs no search service. `search/search.jsx` sets it up,
and the build bundles it with esbuild into `assets/search.js` and `assets/search.css`, running
`npm ci` in `search/` the first time. Docspot's Ask AI chat is off because the site has no backend.

`search/analytics.js` measures the site's audience with the
[Altertable SDK](https://github.com/altertable-ai/altertable-js) in audience mode. `layout.html`
loads it once per page. It records page views and a `download_clicked` event with the release
version, and does nothing on `localhost` or `127.0.0.1`. When you change what it sends, update
`pages/privacy.html` and [PRIVACY.md](../../PRIVACY.md).

## Preview

From the repository root, run:

```sh
make preview
```

Open [the local preview](http://127.0.0.1:8000/). Press `Ctrl+C` to stop the server.
After editing, run `python3 docs/site/build.py` in another terminal and refresh the page.
The build looks up the latest published DMG for Remora on GitHub. Pass
`--repository https://github.com/OWNER/REPO` to preview another repository or `--download-url ''`
to build offline.

## Edit

- Edit the homepage in `pages/home.html` and documentation in the other files under `pages/`.
- The homepage demo uses Apple's macOS 27 Golden Gate wallpaper and built-in app icons. The
  repository README image is a render of the demo's Recall view.
- The four cards under "Work in the apps you already use" carry small screenshots built the same
  way (`.shot` in `assets/site.css`). The README's `docs/images/remora-{rewrite,popover,dictation,chat}.png`
  are 2× renders of those figures at 480 × 300, without the border or rounded corners.
  `remora-desktop.png` is a 1× render of `.demo-stage` at 1088 × 496. Re-render them in light mode,
  with headless Chrome, when you change the cards.
- The popover and chat mock-ups (`.demo-remora`) use the app's own point sizes, where `--pt` is one
  point. Take sizes, labels and tooltips from `EditBarPanel.swift`, `ChatView.swift` and
  `OverlayAppearance.swift`. The icons are inline SVG stand-ins for SF Symbols. `SiteGuardTests`
  checks the popovers' mode names and Return arrow tooltips against the code.
- The homepage's mode cards, the guide's comparison table and the README's mode table explain the
  same four modes. `SiteGuardTests` checks their names, their order and the mode that opens first.
- Give each article section an `h2` with a stable `id`. The build uses these for the table of
  contents and search results.
- Restyle search through the `--docspot-*` variables at the top of `assets/site.css`. They map to
  the site palette, so light and dark mode follow it.
- Use `@ROOT@` for links to this site. For example, link to `@ROOT@docs/rewrite/#edit-mode`.
  The build makes links relative so they work on a GitHub Pages project path or a custom domain.
- Register new articles in `GROUPS` in `build.py`.

## Publish

In the GitHub repository, open **Settings › Pages** and select **GitHub Actions** as the source.
On `main`, the **Website** workflow publishes changes to the site sources or app icon. You can
also run it on demand from **Actions › Website › Run workflow**. The deployment records the site
URL in the `github-pages` environment.

Release changes also rebuild the website from the default branch. The build links the download
buttons to the latest release's DMG when one is available.

The workflow uploads the contents of `dist/site`. GitHub generates the repository links from the
repository that runs the workflow. See [GitHub’s publishing guide](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site).
