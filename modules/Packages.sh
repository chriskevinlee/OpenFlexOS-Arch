#!/bin/bash

Package_List() {
  cat <<EOF
openflexos-configs
dmenu
mousepad
mpv
xclip
feh
rofi
arandr
ttf-nerd-fonts-symbols
xdg-user-dirs
alacritty
lsd
bat
pavucontrol-qt
pipewire-pulse
qt5-graphicaleffects
qt5-quickcontrols2
qt5-svg
qt6-multimedia
qt6-5compat
zsh
zsh-history-substring-search
zsh-syntax-highlighting
zsh-autosuggestions
wget
jq
firefox
ksnip
htop
caja
xarchiver
p7zip
unzip
zip
polkit-gnome
sxiv
qt5ct
qt6ct
kvantum-qt5
lxappearance-gtk3
materia-gtk-theme
dunst
picom
wmctrl
xf86-input-libinput
xbindkeys
sxhkd
playerctl
deepin-calculator
zenity
python-psutil
pacman-contrib
pkgfile
gcc
pkg-config
meson
ninja
xcb-util
libx11
pixman
libdbus
libconfig
libepoxy
libev
uthash
vim
vim-nerdtree
powerline-fonts 
awesome-terminal-fonts 
nerd-fonts
lxappearance
conky
less
python-dbus-fast
gvfs
gvfs-mtp
libmtp
gvfs-afc
libimobiledevice
usbmuxd
gvfs-gphoto2
libgphoto2
udisks2
gvfs-smb
gvfs-nfs
lightdm 
accountsservice 
acl 
python
EOF
}

# Install all
while read -r package; do
  sudo pacman -S --noconfirm --needed "$package"
done < <(Package_List)

yes | sudo pacman -S gvim




# ==========================================
# AUR PACKAGE INSTALLER (NEW)
# ==========================================

AUR=(
    web-greeter
    oh-my-posh-bin
    xautolock
)

(
    # Check that the script is running as root
    if [[ $EUID -ne 0 ]]; then
        echo "[-] This script must be run as root."
        exit 1
    fi

    BUILD_USER=_aurbuilder
    CREATED_USER=false
    SUDOERS_CREATED=false

    # Create unique temporary build directory
    BUILD_ROOT=$(mktemp -d /var/tmp/aur-build.XXXXXXXX) || exit 1
    BUILD_HOME="$BUILD_ROOT/home"
    SUDOERS_FILE="/etc/sudoers.d/openflexos-aurbuilder"

    # Clean up temporary files and permissions
    cleanup() {
        if [[ "$SUDOERS_CREATED" == true ]]; then
            rm -f "$SUDOERS_FILE"
        fi

        if [[ "$CREATED_USER" == true ]]; then
            userdel "$BUILD_USER" 2>/dev/null || true
        fi

        rm -rf "$BUILD_ROOT"
    }

    # Handle failures
    build_failed() {
        echo "[-] $1"
        exit 1
    }

    # Automatically clean up on exit
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    # Install required build dependencies
    echo "[+] Installing build dependencies..."

    pacman -S --needed --noconfirm base-devel git sudo ||
        build_failed "Failed to install build dependencies."

    # Create temporary build user
    if ! id "$BUILD_USER" &>/dev/null; then
        echo "[+] Creating temporary build user ($BUILD_USER)..."

        useradd -r -M -d "$BUILD_HOME" -s /bin/bash "$BUILD_USER" ||
            build_failed "Failed to create build user."

        CREATED_USER=true
    fi

    # Prepare build home
    mkdir -p "$BUILD_HOME" ||
        build_failed "Failed to create build home."

    chown -R "$BUILD_USER":"$(id -gn "$BUILD_USER")" "$BUILD_ROOT" ||
        build_failed "Failed to set directory permissions."

    # Change to an accessible working directory
    cd "$BUILD_ROOT" ||
        build_failed "Failed to enter temporary build directory."

    # Check for existing sudoers file
    if [[ -e "$SUDOERS_FILE" ]]; then
        build_failed "Temporary sudoers file already exists."
    fi

    # Give temporary password-less pacman rights
    echo "[+] Temporarily allowing $BUILD_USER to run pacman..."

    SUDOERS_CREATED=true

    echo "$BUILD_USER ALL=(ALL) NOPASSWD: /usr/bin/pacman" \
        > "$SUDOERS_FILE" ||
        build_failed "Failed to create sudoers file."

    chmod 440 "$SUDOERS_FILE" ||
        build_failed "Failed to set sudoers permissions."

    visudo -cf "$SUDOERS_FILE" ||
        build_failed "Invalid sudoers configuration."

    # ==========================================
    # INSTALL EACH AUR PACKAGE
    # ==========================================

    for PKG in "${AUR[@]}"; do

        echo ""
        echo "=========================================="
        echo "[+] Installing AUR package: $PKG"
        echo "=========================================="

        # Skip packages that are already installed
        if pacman -Q "$PKG" &>/dev/null; then
            echo "[✓] $PKG is already installed. Skipping."
            continue
        fi

        # Prepare package build directory
        BUILD_DIR="$BUILD_ROOT/$PKG"

        mkdir -p "$BUILD_DIR" ||
            build_failed "Failed to create build directory."

        chown "$BUILD_USER":"$(id -gn "$BUILD_USER")" "$BUILD_DIR" ||
            build_failed "Failed to set build permissions."

        # Clone AUR repository
        echo "[+] Cloning AUR repository for $PKG..."

        sudo -u "$BUILD_USER" env HOME="$BUILD_HOME" bash -c '
            cd "$1" || exit 1
            git clone "https://aur.archlinux.org/$2.git" .
        ' bash "$BUILD_DIR" "$PKG" ||
            build_failed "Failed to clone $PKG."

        # Build package
        echo "[+] Building $PKG..."

        sudo -u "$BUILD_USER" env HOME="$BUILD_HOME" bash -c '
            cd "$1" || exit 1
            makepkg -s --noconfirm
        ' bash "$BUILD_DIR" ||
            build_failed "Failed to build $PKG."

        # Find built packages
        # Exclude debug packages and signature files
        mapfile -t PKGFILES < <(
            find "$BUILD_DIR" -maxdepth 1 -type f \
                -name "*.pkg.tar.*" \
                ! -name "*-debug-*.pkg.tar.*" \
                ! -name "*.sig"
        )

        # Check that a package was produced
        if [[ ${#PKGFILES[@]} -eq 0 ]]; then
            build_failed "No package produced for $PKG."
        fi

        # Install built packages
        echo "[+] Installing $PKG..."

        pacman -U --noconfirm "${PKGFILES[@]}" ||
            build_failed "Failed to install $PKG."

        # Verify installation
        if ! pacman -Q "$PKG" &>/dev/null; then
            build_failed "$PKG could not be verified as installed."
        fi

        echo "[✓] $PKG installed successfully."

        # Remove package build directory
        rm -rf "$BUILD_DIR"

    done

    echo ""
    echo "[✓] All AUR packages installed successfully."
    echo "[+] Cleaning up temporary files and permissions..."

) || {
    echo "[-] AUR package installation failed."
    exit 1
}






   



git clone https://github.com/L4ki/Viola-Plasma-Themes /tmp/Viola-Plasma-Themes
cp -r "/tmp/Viola-Plasma-Themes/Viola GTK Themes/Viola-Dark-GTK" /usr/share/themes
