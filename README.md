# sinty-cored

The Sinty Core service of Sinty OS. A Sinty Core is a small computer that runs
your desktop and shows it on paired screens: a TV, a monitor with a thin
client, a laptop shell. Screens send keyboard and pointer input back.

`sinty-cored` runs on the Core. `sinty-screen` runs on a screen and draws on
the Linux framebuffer, reading keyboards and pointers from `/dev/input`. With
`-window` it shows the Core in a window of a running Wayland desktop instead,
so a laptop or a phone can be the screen of another Sinty device.

## How it works

- **Pairing.** Settings on the Core opens a pairing window. The screen shows a
  six digit code, the person types it on the Core. Both sides then hold each
  other's key, and the Core asks `sinty-keyd` to trust the screen.
- **Paired devices.** Two Sinty devices already paired through Nearby skip
  the code: the Core sends its key over that channel, the screen adopts it
  (`sinty-screen -core-id -core-name -core-key`), and the Core trusts the
  screen with `AdmitScreen`.
- **Sessions.** Every session starts with a fresh key exchange signed by both
  identities, then runs AES-256-GCM in each direction. Removing a screen in
  Settings, or revoking it in `sinty-keyd`, ends its session at once.
- **Picture.** The Core captures the signed-in desktop with
  `wlr-screencopy` and waits for damage. When the Core has a V4L2
  memory-to-memory encoder for a format the screen can decode (H.264, HEVC,
  VP8), frames go through it; otherwise the Core sends only the 64x64 tiles
  that changed, compressed in software. Codecs that sit behind a vendor V4L2
  library, such as the Jetson Orin encoder behind `libnvv4l2`, are reached
  through `sinty-v4l2-proxy`, a small helper that loads the library and
  carries the same V4L2 calls over a pipe. Input arrives through the virtual
  pointer and virtual keyboard protocols, with the screen's keyboard layout.
- **Links.** A screen finds the Core on the local network over UDP. Without a
  network the Core opens a Wi-Fi Direct group through `wpa_supplicant`. With a
  USB-C cable it shows up as a network adapter, or as a disk.
- **Phone.** When the device form is `headless`, the Core announces itself
  over Bluetooth LE with a presence characteristic and a write-only control
  characteristic, both encrypted.
- **Identity.** The Core and every screen hold an Ed25519 key. It is sealed
  in the TPM through `sintykey-tpm`, bound to the chip and not to the boot
  measurements, so updates keep it. Without a TPM it stays in a file only
  root can read, and moves into the TPM once one answers. A backup is the key
  and the paired screens, encrypted with a recovery code; restoring it on a
  new or reset Core brings back every pairing. When the TPM no longer opens
  the key, the Core starts with a new one and keeps the old blob, which it
  takes back if the TPM opens it again later.
- **Browsers.** `ShowInBrowser` gives an address on the local network and a
  six digit code. A browser that opens the address and types the code gets
  the desktop over WebRTC, coded as H.264 by the GPU. Five wrong codes
  change the code; an unused code ends after ten minutes.
- **Televisions.** `FindRenderers` looks for UPnP media renderers with SSDP
  and for Cast devices with mDNS. `ShowOnRenderer` points a UPnP renderer at
  an MPEG transport stream of the desktop, served on port 7412 under a random
  path only that renderer may fetch. A Cast device gets the mirroring
  application started over TLS on its port 8009, and the desktop as an
  encrypted H.264 Cast stream over RTP to the UDP port it answers with.
  The search also asks `sinty-nmd` for Wi-Fi Direct peers that advertise a
  Wi-Fi Display receiver. Showing on one forms a Wi-Fi Direct group with it,
  waits on TCP port 7236 for the session it opens, settles a mode and
  profile with it over RTSP, and sends the desktop scaled to that mode as an
  MPEG transport stream over RTP. The group ends with the session.
- **Power.** While a screen is showing the desktop the Core tells
  `sinty-powerd` it is streaming, and which encoder device it uses.

## D-Bus

`dev.sinty.Core1` on the system bus, object `/dev/sinty/Core1`. Methods are
allowed to root and to the person signed in on the Core.

| Member | Signature | |
|---|---|---|
| `Name`, `ID` | property `s` | |
| `PublicKey` | property `s` | The Core's Ed25519 public key, base64. |
| `Screens` | property `a(ssb)` | Paired screens: id, name, connected. |
| `Pairing`, `PairingScreen` | property `b`, `s` | |
| `Route` | property `s` | `cable`, `network`, `direct` or `none`. |
| `Direct` | property `s` | Name of the open Wi-Fi Direct network. |
| `Phone` | property `s` | Last phone that sent a command. |
| `UsbMode` | property `s` | `off`, `network` or `disk`. |
| `Form` | property `s` | Device form reported by `sinty-powerd`. |
| `Encoder` | property `s` | `hardware` or `software`. |
| `Identity` | property `s` | `tpm`, `file`, or `replaced` when the sealed key was lost and a backup should be restored. |
| `StartPairing()` | out `s` | Opens the window for two minutes, returns the route. |
| `ConfirmPairing(code)` / `CancelPairing()` | | |
| `AdmitScreen(id, name)` | | Trusts a screen whose key came over another authenticated channel, such as a paired Nearby device. |
| `RevokeScreen(id)` | | |
| `SetUsbMode(mode)` / `SetForm(form)` | | |
| `Backup(fd)` | in `h`, out `s` | Writes the backup to `fd`, returns the recovery code. |
| `Restore(fd, code)` | in `hs` | |
| `DirectNetwork()` | out `ss` | Name and passphrase of the Wi-Fi Direct network. |
| `PairingRequest(screen)` | signal | |
| `PairingFinished(screen, result)` | signal | `paired`, `wrong-code`, `cancelled` or `failed`. |
| `PhoneCommand(device, command)` | signal | |
| `BrowserAddress`, `BrowserCode` | property `s` | Empty while nothing is shown to browsers. |
| `ShowInBrowser()` | out `ss` | Address and code for a browser. |
| `StopBrowser()` | | |
| `Renderers` | property `a(ss)` | Renderers the last search found: location, name. |
| `Searching` | property `b` | |
| `RendererShowing` | property `s` | Location of the renderer showing the desktop. |
| `FindRenderers()` | | Searches for three seconds, twelve for Wi-Fi Display receivers. |
| `ShowOnRenderer(location)` | in `s` | Takes a location from `Renderers`. |
| `StopRenderer()` | | |
| `RendererFailed(reason)` | signal | |

Errors are `dev.sinty.Core1.Error.` followed by `NotAllowed`, `NotPairing`,
`NoLink`, `NotSupported`, `NotABackup`, `WrongCode`, `NoEncoder`,
`NoDesktop`, `NoNetwork`, `NotFound` or `Failed`.

Screens and browsers connect on TCP port 7412 and look for the Core on UDP
port 7413. Renderer searches, SSDP and mDNS alike, answer on UDP port 7414,
and browser media uses UDP ports 7415 to 7422; `sinty-firewalld` opens all
of them, and TCP port 7236 for Wi-Fi Display sessions. Cast feedback returns
to the port the stream leaves from.

## Building

```sh
make
make test
make check
make install DESTDIR=...
```

Written in [Foundation](https://lang.foundation). Requires the Foundation SDK
and Linux.
