sudo mkdir /var/lib/openflexos-lightdm

sudo ln -s /etc/openflexos/usr/share/web-greeter/themes/openflexos /usr/share/web-greeter/themes/openflexos

sudo cp /etc/openflexos/systemd/system/openflexos-lightdm-faces.service /etc/systemd/system/openflexos-lightdm-faces.service
sudo cp /etc/openflexos/systemd/system/openflexos-lightdm-faces.timer  /etc/systemd/system/openflexos-lightdm-faces.timer


PAM_FILE="/etc/pam.d/lightdm"
PAM_LINE="session optional pam_exec.so /etc/openflexos/usr/local/bin/openflexos-lightdm-save-user"
grep -Fxq "$PAM_LINE" "$PAM_FILE" || echo "$PAM_LINE" | sudo tee -a "$PAM_FILE" > /dev/null

sudo sed -i '/^[[:space:]]*#greeter-session=/i greeter-session=web-greeter' /etc/lightdm/lightdm.conf
sudo sed -i '/^[[:space:]]*theme[[:space:]]*=/{
i theme = "openflexos"
s/^/#/
}' /etc/lightdm/web-greeter.toml



sudo systemctl daemon-reload
sudo systemctl enable lightdm
sudo systemctl enable openflexos-lightdm-faces.service
sudo systemctl enable --now openflexos-lightdm-faces.timer













chmod +x /etc/openflexos/usr/local/bin/*

cp ./OpenFlexOS-Extras.sh /etc/openflexos/usr/local/bin/OpenFlexOS-Extras.sh
cp ./OpenFlexOS-Hardware-Manager.sh /etc/openflexos/usr/local/bin/OpenFlexOS-Hardware-Manager.sh

ln -s /etc/openflexos/usr/share/applications/OpenFlexOS_Wallpaper.desktop /usr/share/applications/OpenFlexOS_Wallpaper.desktop
echo "export PATH='/etc/openflexos/usr/local/bin:$PATH'" > /etc/profile.d/custom_paths.sh

SWAP_INFO=$(swapon --show --noheadings)
SWAP_DEVICE=$(echo "$SWAP_INFO" | awk '{print $1}')
sed -i 's/HOOKS=(base udev autodetect modconf block filesystems keyboard fsck)/HOOKS=(base udev autodetect modconf block filesystems keyboard resume fsck)/' /etc/mkinitcpio.conf
mkinitcpio -P
sed -i "s|GRUB_CMDLINE_LINUX=\"\"|GRUB_CMDLINE_LINUX=\"resume=$SWAP_DEVICE\"|" /etc/default/grub
grub-mkconfig -o /boot/grub/grub.cfg

sed -i '$a # Preserve HOME when running vim via sudo\nDefaults!/usr/bin/vim env_keep += "HOME"' /etc/sudoers
sed -i 's/# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers
sed -i  's|SHELL=/usr/bin/bash|SHELL=/usr/bin/zsh|' /etc/default/useradd
sed -i 's/#Color/Color/' /etc/pacman.conf
sed -i 's/#VerbosePkgLists/VerbosePkgLists/' /etc/pacman.conf
sed -i '/^#ParallelDownloads = 5/a ILoveCandy' /etc/pacman.conf

mkdir /usr/share/zsh/plugins/zsh-sudo
wget https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/plugins/sudo/sudo.plugin.zsh -P /usr/share/zsh/plugins/zsh-sudo
pkgfile -u

echo "QT_QPA_PLATFORMTHEME=qt5ct" >> /etc/environment
echo "QT_AUTO_SCREEN_SCALE_FACTOR=0" >> /etc/environment
echo "QT_SCALE_FACTOR=1" >> /etc/environment
echo "QT_FONT_DPI=96" >> /etc/environment
