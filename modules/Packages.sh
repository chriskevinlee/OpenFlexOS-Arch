#!/bin/bash

Package_List() {
  cat <<EOF
openflexos-configs
dmenu
mousepad
mpv
xclip
xscreensaver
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

### Installing Picom
cd /tmp
git clone https://github.com/FT-Labs/picom.git
cd picom
meson setup --buildtype=release build
ninja -C build
ninja -C build install


PKG=web-greeter

BUILD_USER=_aurbuilder
BUILD_HOME=/tmp/${BUILD_USER}-home
BUILD_DIR=/tmp/${PKG}-build

# Clean up temporary sudo permissions on failure
build_failed() {
    echo "[-] $1"
    rm -f "/etc/sudoers.d/$BUILD_USER"
    exit 1
}

# Create temporary build user
if ! id "$BUILD_USER" &>/dev/null; then
    echo "[+] Creating temporary build user ($BUILD_USER)"
    useradd -r -m -d "$BUILD_HOME" -s /bin/bash "$BUILD_USER" ||
        build_failed "Failed to create build user."
fi

# Give temporary password-less pacman rights
echo "[+] Temporarily allowing $BUILD_USER to run pacman without password..."

echo "$BUILD_USER ALL=(ALL) NOPASSWD: /usr/bin/pacman" > "/etc/sudoers.d/$BUILD_USER"
chmod 440 "/etc/sudoers.d/$BUILD_USER"

# Prepare build directory
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR" "$BUILD_HOME"

chown -R "$BUILD_USER":"$BUILD_USER" "$BUILD_DIR" "$BUILD_HOME"

# Clone AUR repository
echo "[+] Cloning AUR repo..."

sudo -u "$BUILD_USER" bash -c "
    cd '$BUILD_DIR' || exit 1
    git clone https://aur.archlinux.org/${PKG}.git .
" || build_failed "Failed to clone AUR repository."

# Build package
echo "[+] Building package..."

sudo -u "$BUILD_USER" bash -c "
    cd '$BUILD_DIR' || exit 1
    export HOME='$BUILD_HOME'
    makepkg -s --noconfirm --skippgpcheck
" || build_failed "Failed to build $PKG."

# Find the built package (exclude debug and signature files)
PKGFILE=$(find "$BUILD_DIR" -maxdepth 1 -type f \
    -name "${PKG}-*.pkg.tar.*" \
    ! -name "${PKG}-debug-*" \
    ! -name "*.sig" |
    sort -V | tail -n1)

# Check that a package was produced
if [[ -z "$PKGFILE" ]]; then
    build_failed "Build failed: no package produced."
fi

# Install the main package
echo "[+] Installing ${PKGFILE}..."

pacman -U --noconfirm "$PKGFILE" ||
    build_failed "Failed to install $PKG."

# Verify installation
if ! pacman -Q "$PKG" >/dev/null 2>&1; then
    build_failed "$PKG is not installed!"
fi

# Verify greeter session file exists
if [[ ! -f /usr/share/xgreeters/web-greeter.desktop ]]; then
    build_failed "Web Greeter session file is missing!"
fi

# Clean up temporary files and user
echo "[+] Cleaning up temporary files and user..."

rm -f "/etc/sudoers.d/$BUILD_USER"
userdel -r "$BUILD_USER" 2>/dev/null || true
rm -rf "$BUILD_DIR" "$BUILD_HOME"

echo "[✓] web-greeter installed successfully."







### install ohmyposh
sudo curl -s https://ohmyposh.dev/install.sh | sudo bash -s -- -d /usr/local/bin

git clone https://github.com/L4ki/Viola-Plasma-Themes /tmp/Viola-Plasma-Themes
cp -r "/tmp/Viola-Plasma-Themes/Viola GTK Themes/Viola-Dark-GTK" /usr/share/themes
