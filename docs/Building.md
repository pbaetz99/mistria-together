[Docs home](README.md) · [Install](Installation.md) · [Play together](Playing-Together.md) · [Features](Features.md) · [Known issues](Known-Issues.md) · [Settings](Settings.md) · [FAQ](FAQ.md) · [Roadmap](Roadmap.md) · [Beta](Beta.md)

# Build it yourself

You do **not** need this page to play. The finished packages are on the [beta release page](https://github.com/pbaetz99/mistria-together/releases/tag/beta-channel). This page is for people who want to check the code, or change it.

What is in which folder is explained in [SOURCE.md](../SOURCE.md) and [native/BUILD.md](../native/BUILD.md).

> [!WARNING]
> **This mod runs code on your computer.** Mistria Together is not just game data. Its loader and network part are native programs that run inside the game with the same rights as your user account, and they connect to the internet. Use it with care and at your own risk.
>
> - **Download it only from the official page:** <https://github.com/pbaetz99/mistria-together>. Do not use re-uploads, mirrors, "fixed" versions or files someone sends you in a chat. They can contain anything.
> - Only play with people you trust, and never post your invite code in public.
> - Back up your saves first.
> - Get the source only from the official page too. A fork or copy can contain other code.

## Read this first

- **Both players need the same build.** The game only compares the version number. If only one of you has a changed build with the same number, you can connect, but your two worlds may drift apart.
- **Your own build still updates itself.** As soon as a newer official beta is out, the updater replaces your files with the official ones. (On Linux only if the installer script was used at some time.) See [Turn automatic updates off](Manual-Install.md#turn-automatic-updates-off).
- **Back up your saves** before you play with your own build.

## The mod needs no compiler

Only four files are compiled, two for Linux and two for Windows. The mod itself, the folder `Multiplayer` in the release zip, is plain text (GML and TOML). The mod installer (MOMI) checks it and builds it into the game when you install.

So if you only want to change the mod: unpack the release zip, edit the files in `Multiplayer`, and [install it by hand](Manual-Install.md).

## What you need

Everything is built **on Linux**, the Windows files too. There are no build files for Windows itself; use WSL there (see below).

You need `git`, `make`, `python3` (3.11 or newer), `gcc` (12 or newer), `clang` (16 or newer), `lld`, `llvm` and `binutils`.

**Arch, CachyOS**

```bash
sudo pacman -S --needed git make python gcc clang lld llvm binutils unzip curl
```

**Ubuntu 24.04 or newer, Debian 13 or newer**

```bash
sudo apt install git make python3 gcc clang lld llvm binutils unzip curl
```

**Fedora**

```bash
sudo dnf install git make python3 gcc clang lld llvm binutils unzip curl
```

Ubuntu 22.04 and Debian 12 come with a compiler that is too old.

**Windows:** install WSL. Open PowerShell as administrator, run this, and restart the PC:

```powershell
wsl --install
```

Then open *Ubuntu* from the start menu and follow the Ubuntu steps. All commands below run in that window. Work in your Linux home folder there, not under `/mnt/c`.

> **Tried on:** Arch-based Linux with clang 23.1.7 and gcc 16.2.1, and a clean Ubuntu 24.04 (clang 18.1.3): the `apt` line above and all four builds worked. The commands for Debian, Fedora and WSL are **not tried yet**.

## Get the source

1. Download it.

   ```bash
   git clone https://github.com/pbaetz99/mistria-together.git
   ```

2. Go into the folder. All commands below start here.

   ```bash
   cd mistria-together
   ```

## Build the four files

1. Linux, network part:

   ```bash
   make -C native/net libmpnet.so
   ```

2. Linux, loader:

   ```bash
   make -C native/shim-spike libmpshim.so
   ```

3. Windows, network part:

   ```bash
   make -C native/net win
   ```

4. Windows, loader. It must pass on every call that the game's own `steam_api64.dll` knows, so it needs that file. Make a folder for it:

   ```bash
   mkdir -p "$HOME/mistria-steam-dll"
   ```

5. Copy the **original** `steam_api64.dll` from a Windows installation of the game into that folder. If the mod is installed there, the original is called `steam_api64_orig.dll`; copy that one and name it `steam_api64.dll`. In WSL, your Windows drive is under `/mnt/c`.

6. Build the loader:

   ```bash
   make -C native/shim-windows DEPOT="$HOME/mistria-steam-dll" build/steam_api64.dll
   ```

   The path must not contain spaces.

You only play on Linux? Steps 1 and 2 are enough.

| Built file | Name in the release zip |
|---|---|
| `native/net/libmpnet.so` | `shim/libmpnet.so` (Linux) |
| `native/shim-spike/libmpshim.so` | `shim/libmpshim.so` (Linux) |
| `native/net/build/win/mpnet.dll` | `shim/mpnet.dll` (Windows) |
| `native/shim-windows/build/steam_api64.dll` | `shim/steam_api64.dll` (Windows) |

## Compare with a release

Download the release zip of the same version into the source folder first. Build with `LC_ALL=en_US.UTF-8` in front of each `make` command, in a fresh clone (`locale -a` must list `en_US.utf8`). Another system language changes the order inside the network part (`libmpnet.so`), and with it its checksum. (`libmpshim.so` is the same in every language.) Run the four builds again that way first.

1. Checksums of your Linux files:

   ```bash
   sha256sum native/net/libmpnet.so native/shim-spike/libmpshim.so
   ```

2. Checksum of the released network part:

   ```bash
   unzip -p Mistria-Together-Beta-Linux.zip '*/shim/libmpnet.so' | sha256sum
   ```

3. Checksum of the released loader:

   ```bash
   unzip -p Mistria-Together-Beta-Linux.zip '*/shim/libmpshim.so' | sha256sum
   ```

For beta15.1 we built all four files from a fresh copy of this source (27 December 2026). The two Linux files were identical to the release (built with `LC_ALL=en_US.UTF-8`). The two Windows files were identical too, except for the build time that is stored inside. With other compiler versions the bytes can differ although nothing is wrong. How to compare the Windows files: [native/BUILD.md](../native/BUILD.md#compare-with-a-release).

## What is missing in the public source

Some parts are taken from the game or rewritten from its text. They belong to NPC Studio, so they are only in the finished packages. [SOURCE.md](../SOURCE.md#not-included) has the full list.

| Missing | What happens in a package built from this source |
|---|---|
| The three rooms of the second house (`.tmx` files) | The mod installer accepts the package, but the second house has no rooms. We never started the game with such a package. **Do not use it for a real farm.** |
| Villager lines rewritten for two players | The game shows its normal lines. |
| Our tests and the test lab | Nothing for players. The test commands in the Makefiles do not run. |

The easy way around it: do not build a whole package. Take the release zip and replace only the files you changed. Then nothing is missing.

## Install your own build

1. Download the release zip of the same version into the source folder and unpack it there.
2. Copy your built files into its `shim` folder. On Linux:

   ```bash
   cp native/net/libmpnet.so native/shim-spike/libmpshim.so Mistria-Together-Beta-Linux/shim/
   ```

   For Windows:

   ```bash
   cp native/net/build/win/mpnet.dll native/shim-windows/build/steam_api64.dll Mistria-Together-Beta-Windows/shim/
   ```

3. Go on with the steps for [Windows](Manual-Install.md#windows-by-hand) or [Linux](Manual-Install.md#linux-by-hand). Use your changed folder instead of downloading and unpacking the zip.

Use the manual steps here, not the script: if the same version is already installed, the script says "Already on beta" and may change nothing.

Give the finished folder to your partner too, so that both of you have the same build.

## Build whole packages

Only for people who want to make the two zips themselves. The script also checks the mod against the game's own code, so it needs that code from **your** installation. The mod must be installed in it.

These steps are for Linux. In WSL, `GAME` is the folder under `/mnt/c`.

1. Set the game folder:

   ```bash
   GAME="$HOME/.local/share/Steam/steamapps/common/Fields of Mistria"
   ```

2. Make a folder for the game's code:

   ```bash
   mkdir -p ~/.cache/mistria-ref/build-27421739/assets ~/.cache/mistria-ref/momi-0.18.0/assets
   ```

3. Unpack the code of the plain game (1.0.9):

   ```bash
   unzip -q "$GAME/assets.bak.zip" "gml/*" -d ~/.cache/mistria-ref/build-27421739/assets
   ```

4. Unpack the code that the mod installer adds:

   ```bash
   unzip -q "$GAME/assets.zip" "gml/scripts/mmapi/*" -d ~/.cache/mistria-ref/momi-0.18.0/assets
   ```

5. The folders come out of the game's archive without access rights. Give yourself access:

   ```bash
   chmod -R u+rwX ~/.cache/mistria-ref
   ```

6. The script also wants the code of game 1.0.8. If you do not have it, let it check 1.0.9 twice:

   ```bash
   ln -s build-27421739 ~/.cache/mistria-ref/build-25915137
   ```

7. The code checker is inside the mod installer. Download the installer:

   ```bash
   curl -fLO https://github.com/pbaetz99/Mods-of-Mistria-Installer/releases/download/v0.18.0-mt.1/ModsOfMistriaInstaller-cli-linux
   ```

8. Allow it to run:

   ```bash
   chmod +x ModsOfMistriaInstaller-cli-linux
   ```

9. Start it once. It only prints its version and unpacks the checker to `~/.net`:

   ```bash
   ./ModsOfMistriaInstaller-cli-linux --version
   ```

10. Allow the checker to run too:

    ```bash
    chmod +x ~/.net/ModsOfMistriaInstaller-cli-linux/*/momi-gml-check
    ```

11. Build both zips. You need the folder with the original `steam_api64.dll` from [Build the four files](#build-the-four-files):

    ```bash
    DEPOT="$HOME/mistria-steam-dll" tools/package.sh --beta
    ```

The zips are then in `dist`. They lack the parts listed [above](#what-is-missing-in-the-public-source).

If the script stops with `Private path or name`, your Linux user name is also a word in the mod (short names such as `user`, `max` or `tom` are). Use another user name, or [replace files in the release zip](#install-your-own-build) instead.

---

<sub>Fields of Mistria is a trademark of NPC Studio. Mistria Together is an unofficial fan-made mod and is not affiliated with NPC Studio.</sub>
