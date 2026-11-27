# sing-box

The Lumen app bundle (`Lumen.app/Contents/Resources/core/sing-box`) contains an
unmodified **sing-box** binary (macOS arm64). Release DMGs are built by GitHub Actions
with the official sing-box release binary of the version pinned in
`.github/workflows/build.yml` (`SINGBOX_VERSION`, currently 1.14.4); local builds use
the Homebrew binary.

- License: GPL-3.0-or-later. The copyright notice is in [`LICENSE`](LICENSE);
  the full text of the license is at https://www.gnu.org/licenses/gpl-3.0.html
- Source code: https://github.com/SagerNet/sing-box (for 1.14.4:
  https://github.com/SagerNet/sing-box/tree/v1.14.4)

Lumen runs sing-box as a separate process and talks to it only through its JSON
config file and command line. Lumen's own code is MIT-licensed (see the root `LICENSE`).
