# Publishing Lidlog 1.0.0 (run these yourself)

Nothing here has been run. Each GitHub command uses the runtuck token for that one command only, so the work
`gh` login and the work Keychain credentials are never touched.

## Token

runtuck is already a second `gh` account on this Mac, so `gh auth token --user runtuck` gives its token for one
command without switching the active (work) login. Check it first; this must print `runtuck`:

```bash
GH_TOKEN="$(gh auth token --user runtuck)" gh api user --jq .login
```

## 1. Create the public repo (adds the `origin` remote, does not push)

```bash
cd ~/dev/lidlog && GH_TOKEN="$(gh auth token --user runtuck)" gh repo create runtuck/lidlog --public --description "How much battery your MacBook lost with the lid closed, and what woke it. Free, open source menu bar app." --source . --remote origin
```

## 2. Push main

```bash
cd ~/dev/lidlog && GH_TOKEN="$(gh auth token --user runtuck)" git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push -u origin main
```

## 3. Tag v1.0.0 and push the tag (this starts the Release workflow)

```bash
cd ~/dev/lidlog && git tag -a v1.0.0 -m "Lidlog 1.0.0"
```

```bash
cd ~/dev/lidlog && GH_TOKEN="$(gh auth token --user runtuck)" git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push origin v1.0.0
```

The workflow runs the tests, rebuilds the app on GitHub, and publishes the release with `Lidlog-1.0.0.zip`,
`lidlog-cli-1.0.0.zip` and `SHA256SUMS.txt`. Because it is a fresh build, its checksums differ from the local ones on
the review page; the `SHA256SUMS.txt` attached to the release is the one that counts.

## 4. Watch it and check the release

```bash
GH_TOKEN="$(gh auth token --user runtuck)" gh run watch --repo runtuck/lidlog
```

```bash
GH_TOKEN="$(gh auth token --user runtuck)" gh release view v1.0.0 --repo runtuck/lidlog
```

## Only if the workflow fails: publish the locally reviewed build instead

```bash
cd ~/dev/lidlog && awk '/^## \[1.0.0\]/{f=1;next}/^## \[/{f=0}f' CHANGELOG.md > /tmp/lidlog-notes.md && GH_TOKEN="$(gh auth token --user runtuck)" gh release create v1.0.0 dist/Lidlog-1.0.0.zip dist/lidlog-cli-1.0.0.zip dist/SHA256SUMS.txt --repo runtuck/lidlog --title "Lidlog 1.0.0" --notes-file /tmp/lidlog-notes.md
```

## After the release

- Download link for YouTube: https://github.com/runtuck/lidlog/releases/latest (replace `DOWNLOAD_LINK_HERE` in
  `release/youtube.md` twice: description and pinned comment).
- Upload `release/video/lidlog-launch-1080p.mp4` with `release/youtube/thumbnail.png`.
