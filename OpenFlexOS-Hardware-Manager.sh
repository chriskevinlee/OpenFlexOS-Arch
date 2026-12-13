#!/usr/bin/env bash
# OpenFlexOS Hardware Manager v1.1.1
# Read-only scan by default. Interactive actions require confirmation.
set -u
shopt -s nullglob
export LC_ALL=C
command -v pacman >/dev/null || { echo 'This tool requires Arch Linux or an Arch-based system.'; exit 1; }
case "${1:---scan}" in --scan|--setup|--install|--menu|--repair|--optional|--details|--export|--summary) ;; *) echo "Usage: $0 [--scan|--setup|--install|--menu|--repair|--optional|--details|--export|--summary]"; exit 2;; esac
mode=${1:---scan}
# 1. User interface: simple setup and advanced tools.
advanced_menu() {
    while true; do
        printf '\n=== Advanced hardware tools ===\n1) Scan hardware\n2) Select recommended packages\n3) Select optional packages\n4) Review hardware service configuration\n5) Detailed hardware report\n6) Export hardware report\n7) Hardware summary\n0) Back\n'
        read -r -p 'Selection: ' choice || return 0
        case "$choice" in
            1) bash "$0" --scan;;
            2) bash "$0" --install;;
            3) bash "$0" --optional;;
            4) bash "$0" --repair;;
            5) bash "$0" --details;;
            6) bash "$0" --export;;
            7) bash "$0" --summary;;
            0) return 0;;
            *) echo 'Invalid selection';;
        esac
    done
}
if [[ $mode == --menu ]]; then
    while true; do
        printf '\n=== OpenFlexOS Hardware Manager v1.1.1 ===\n1) Automatic hardware setup\n2) Install optional hardware software\n3) Advanced hardware tools\n0) Exit\n'
        read -r -p 'Selection: ' choice || exit 0
        case "$choice" in
            1) bash "$0" --setup;;
            2) bash "$0" --optional;;
            3) advanced_menu;;
            0) exit 0;;
            *) echo 'Invalid selection';;
        esac
    done
fi
# Guided setup uses the existing package selection and repair safeguards.
if [[ $mode == --setup ]]; then
    echo '=== Automatic hardware setup ==='
    echo 'Detecting hardware and checking recommended packages...'
    bash "$0" --summary || exit 1
    bash "$0" --install || { echo 'Package selection or installation failed; setup stopped.'; exit 1; }
    bash "$0" --repair || exit 1
    echo 'Setup review complete. Optional software is available from the main menu.'
    exit 0
fi
# 2. Report and service actions.
if [[ $mode == --export ]]; then
    read -r -p 'Report directory [current directory]: ' directory || exit 0
    directory=${directory:-.}
    [[ -d $directory ]] || { echo 'Directory does not exist.'; exit 1; }
    report=$(mktemp "$directory/OpenFlexOS-Hardware-$(date +%Y%m%d-%H%M%S)-XXXXXX.txt") || exit 1
    if NO_COLOR=1 bash "$0" --details > "$report" 2>&1; then
        printf 'Report saved: %s\nReview hardware details before sharing.\n' "$report"
    else
        printf 'Scan failed; partial report: %s\n' "$report"; exit 1
    fi
    exit 0
fi
if [[ $mode == --summary ]]; then
    set -o pipefail
    NO_COLOR=1 bash "$0" --scan | awk '/^Manufacturer:|^Model:|^Motherboard:|^CPU:|^System type:|^Virtualization:/{print} /^=== Hardware summary ===/{show=1} show{print}'
    exit $?
fi
# Shared service configuration helpers (never change services without consent).
detect_vm() {
    local result=unknown
    if command -v systemd-detect-virt >/dev/null; then
        result=$(systemd-detect-virt --vm 2>/dev/null || true)
        result=${result:-unknown}
    fi
    if [[ -r /sys/class/dmi/id/product_name ]] && [[ $(< /sys/class/dmi/id/product_name) == VirtualBox ]]; then result=oracle; fi
    printf '%s' "$result"
}
configure_service() {
    local unit=$1 label=$2 answer
    if systemctl is-active --quiet "$unit" && systemctl is-enabled --quiet "$unit"; then
        echo "$label service already active and enabled."
        return 0
    fi
    echo "Proposed action: sudo systemctl enable --now $unit"
    read -r -p "Enable $label now and at boot? [y/N] " answer || return 0
    if [[ $answer =~ ^[Yy]([Ee][Ss])?$ ]]; then
        sudo systemctl enable --now "$unit" || return 1
        systemctl is-active "$unit" || return 1
        systemctl is-enabled "$unit" || return 1
    else
        echo 'Configuration cancelled.'
    fi
}
configure_vbox() {
    [[ $(detect_vm) == oracle ]] || return 0
    if ! pacman -Q virtualbox-guest-utils >/dev/null 2>&1; then
        echo 'VirtualBox guest utilities missing. Use optional packages first.'
        return 0
    fi
    configure_service vboxservice.service 'VirtualBox guest'
}
if [[ $mode == --repair ]]; then
    echo '=== Available hardware repairs ==='
    echo 'Supported service configuration: Bluetooth and VirtualBox guest integration.'
    status=0
    if ! compgen -G '/sys/class/bluetooth/hci*' >/dev/null; then
        echo 'No Bluetooth controller exposed. No Bluetooth repair applicable.'
    elif ! pacman -Q bluez >/dev/null 2>&1; then
        echo 'Bluetooth controller detected, but bluez is missing. Use recommended packages first.'
    else
        configure_service bluetooth.service Bluetooth || status=1
    fi
    configure_vbox || status=1
    exit "$status"
fi
# 3. Detection helpers and package tracking.
# Keep the same probes for package selection, but suppress the verbose report.
if [[ $mode == --install || $mode == --optional ]]; then
    exec 3>&1 1>/dev/null
fi
declare -a missing=() recommended=() optional=()
category=Optional
red= yellow= green= reset=
if [[ -t 1 && ${TERM:-dumb} != dumb && ! ${NO_COLOR+x} ]]; then
    red=$'\e[91m'; yellow=$'\e[93m'; green=$'\e[92m'; reset=$'\e[0m'
fi
declare -A seen=() installed_seen=()
detected=0; unknown=0; bound=0; unbound=0
read_sys() { if [[ -r "$1" ]]; then tr -d '\n' < "$1"; else printf 'Unknown'; fi; }
exists() { compgen -G "$1" >/dev/null; }
feature() {
    local name=$1 state=$2 p; shift 2
    if [[ $state == Detected ]]; then
        ((detected+=1)); printf '\n%-25s %s%s%s\n' "$name" "$green" "$state" "$reset"
    else
        ((unknown+=1)); if [[ $mode != --details ]]; then
            [[ ${vm:-none} != oracle ]] || return 0
            if [[ ${system_type:-Unknown} == Desktop ]]; then
                case "$name" in 'Battery monitoring'|Touchpad|Touchscreen|'Orientation / IIO sensors'|'Screen brightness'|'Keyboard backlight') return 0;; esac
            fi
        fi
        printf '\n%-25s %s\n' "$name" "$state"
    fi
    [[ $state == 'Detected' ]] || return 0
    for p in "$@"; do
        if pacman -Q "$p" >/dev/null 2>&1; then
            printf '  %s[installed]%s %s\n' "$green" "$reset" "$p"; installed_seen[$p]=1
        else
            local color=$yellow; [[ $category != Recommended ]] || color=$red
            printf '  %s[missing: %s]%s %s\n' "$color" "$category" "$reset" "$p"
            if [[ ! ${seen[$p]+yes} ]]; then missing+=("$p"); seen[$p]=1; if [[ $category == Recommended ]]; then recommended+=("$p"); else optional+=("$p"); fi; fi
        fi
    done
}
probe() { local name=$1 pattern=$2; shift 2; if exists "$pattern"; then feature "$name" Detected "$@"; else feature "$name" 'Not detected / unknown'; fi; }
service() { printf '  Service %-23s %s / %s\n' "$1" "$(systemctl is-enabled "$1" 2>/dev/null || true)" "$(systemctl is-active "$1" 2>/dev/null || true)"; }
# 4. System identification and common hardware detection.
printf '=== OpenFlexOS Hardware Manager v1.1.1 ===\nManufacturer: %s\n' "$(read_sys /sys/class/dmi/id/sys_vendor)"
product_name=$(read_sys /sys/class/dmi/id/product_name)
case "${product_name,,}" in
    'system product name'|'to be filled by o.e.m.'|'default string'|'unknown'|'') [[ $mode != --details ]] || printf 'Model: %s\n' "$product_name";;
    *) printf 'Model: %s\n' "$product_name";;
esac
if [[ $mode == --details ]]; then printf 'Chassis: %s\n' "$(read_sys /sys/class/dmi/id/chassis_type)"; fi
printf 'Kernel: %s\nSession: %s\n' "$(uname -r)" "${XDG_SESSION_TYPE:-unknown}"
vm=$(detect_vm)
chassis=$(read_sys /sys/class/dmi/id/chassis_type)
case "$chassis" in
    3|4|5|6|7|13|15|16|24|35|36) system_type=Desktop;;
    8|9|10|14|30|31|32) system_type=Laptop;;
    17|23|28|29) system_type=Server;;
    *) system_type=Unknown;;
esac
[[ $vm == none || $vm == unknown ]] || system_type='Virtual Machine'
cpu_model=$(awk -F ': *' '/^model name[[:space:]]*:/{print $2; exit}' /proc/cpuinfo)
printf 'System type: %s\nMotherboard: %s %s\nCPU: %s\nVirtualization: %s\n' "$system_type" "$(read_sys /sys/class/dmi/id/board_vendor)" "$(read_sys /sys/class/dmi/id/board_name)" "${cpu_model:-Unknown}" "$vm"
if [[ $vm == oracle ]]; then
    category=Optional
    feature 'VirtualBox guest utilities' Detected virtualbox-guest-utils
    service vboxservice.service
    if pacman -Q virtualbox-guest-utils >/dev/null 2>&1 && { ! systemctl is-active --quiet vboxservice.service || ! systemctl is-enabled --quiet vboxservice.service; }; then
        echo '  [configuration] VirtualBox guest service needs review; use hardware service configuration.'
    fi
    echo '  Guest integration is optional; verify host compatibility and existing Guest Additions.'
fi
category=Recommended
probe 'Screen brightness' '/sys/class/backlight/*' brightnessctl
probe 'Keyboard backlight' '/sys/class/leds/*kbd_backlight*' brightnessctl
probe 'Bluetooth' '/sys/class/bluetooth/hci*' bluez bluez-utils
category=Optional
probe 'Bluetooth graphical manager' '/sys/class/bluetooth/hci*' blueman
category=Recommended
if exists "/sys/class/bluetooth/hci*" || [[ $vm != oracle || $mode == --details ]]; then service bluetooth.service; fi
if exists "/sys/class/bluetooth/hci*" && ! systemctl is-active --quiet bluetooth.service; then
    echo "  [configuration] Bluetooth service inactive; enable only if desired."
    echo "  Suggested: sudo systemctl enable --now bluetooth.service"
fi
category=Optional
wifi=0
for d in /sys/class/net/*; do [[ -d "$d/wireless" || -e "$d/phy80211" ]] && wifi=1; done
if (( wifi )); then feature 'Wi-Fi' Detected iw; service NetworkManager.service; else feature 'Wi-Fi' 'Not detected / unknown'; fi
battery=0
for d in /sys/class/power_supply/*; do [[ $(read_sys "$d/type") == Battery ]] && battery=1; done
if (( battery )); then feature 'Battery monitoring' Detected upower acpi; else feature 'Battery monitoring' 'Not detected / unknown'; fi
if (( battery )) || [[ $mode == --details || ( $vm != oracle && $system_type != Desktop ) ]]; then
    service tlp.service
    service power-profiles-daemon.service
fi
if (( battery )) && ! systemctl is-active --quiet tlp.service && ! systemctl is-active --quiet power-profiles-daemon.service; then
    echo "  [optional] Neither TLP nor power-profiles-daemon is active. Other managers may exist; choose only one compatible manager."
fi
probe 'Webcam / video device' '/sys/class/video4linux/video*' v4l-utils
probe 'Audio hardware' '/sys/class/sound/card[0-9]*' pavucontrol
temp_found=0
for f in /sys/class/hwmon/hwmon*/temp*_input; do [[ -r $f ]] && temp_found=1; done
if (( temp_found )); then feature 'Temperature sensors' Detected lm_sensors; else feature 'Temperature sensors' 'Not detected / unknown'; fi
probe 'Wireless radio controls' '/sys/class/rfkill/rfkill*' util-linux
probe 'Orientation / IIO sensors' '/sys/bus/iio/devices/iio:device*'
probe 'Thunderbolt devices' '/sys/bus/thunderbolt/devices/*'
touchpad=0; touchscreen=0
for d in /sys/class/input/event*; do
    props=$(udevadm info --query=property --path="$d" 2>/dev/null || true)
    grep -qx 'ID_INPUT_TOUCHPAD=1' <<< "$props" && touchpad=1
    grep -qx 'ID_INPUT_TOUCHSCREEN=1' <<< "$props" && touchscreen=1
done
input_packages=(libinput)
[[ ${XDG_SESSION_TYPE:-} == x11 ]] && input_packages+=(xf86-input-libinput)
if (( touchpad )); then feature 'Touchpad' Detected "${input_packages[@]}"; else feature 'Touchpad' 'Not detected / unknown'; fi
if (( touchscreen )); then feature 'Touchscreen' Detected "${input_packages[@]}"; else feature 'Touchscreen' 'Not detected / unknown'; fi
category=Recommended
if [[ $vm == none ]] && grep -q 'AuthenticAMD' /proc/cpuinfo; then feature 'AMD CPU microcode' Detected amd-ucode; fi
if [[ $vm == none ]] && grep -q 'GenuineIntel' /proc/cpuinfo; then feature 'Intel CPU microcode' Detected intel-ucode; fi
[[ $vm == none ]] || echo '  CPU microcode recommendations skipped: guest or unknown virtualization status.'
feature 'Hardware inventory tools' Detected pciutils usbutils
for d in /sys/bus/pci/devices/*; do
    vendor=$(read_sys "$d/vendor"); class=$(read_sys "$d/class")
    if [[ $vendor == 0x1002 && $class == 0x03* ]]; then
        feature 'AMD graphics' Detected mesa linux-firmware-amdgpu
        category=Optional; feature 'AMD Vulkan support' Detected vulkan-radeon; category=Recommended
    fi
    if [[ $vendor == 0x10ec && $class == 0x0280* ]]; then feature 'Realtek wireless firmware' Detected linux-firmware-realtek; fi
done
# 5. PCI drivers and device-specific recommendations.
printf '\n=== PCI driver diagnosis ===\n'
for d in /sys/bus/pci/devices/*; do
    vendor=$(read_sys "$d/vendor"); class=$(read_sys "$d/class"); device=$(read_sys "$d/device")
    case "$class" in
        0x03*) kind=Graphics;; 0x0200*) kind=Ethernet;; 0x0280*) kind=Wireless/network;;
        0x0401*|0x0403*|0x0480*) kind=Audio/multimedia;; 0x0108*) kind=NVMe;; 0x0106*) kind=SATA;;
        *) continue;;
    esac
    driver=unbound
    [[ ! -L $d/driver ]] || driver=$(basename "$(readlink "$d/driver")")
    printf '  %s %s [%s:%s]: %s\n' "$kind" "${d##*/}" "${vendor#0x}" "${device#0x}" "$driver"
    if [[ $driver == unbound ]]; then
        ((unbound+=1))
        echo '    [review] No driver bound; device may be disabled, unused or missing support.'
    else
        ((bound+=1))
    fi
    category=Optional
    case "$kind:$vendor:$driver" in
        Graphics:0x8086:i915|Graphics:0x8086:xe)
            feature 'Intel graphics utilities' Detected mesa vulkan-intel;;
        Graphics:0x10de:*)
            echo '    NVIDIA: verify exact GPU, kernel and driver branch before installing or changing drivers.'
            if [[ $driver == nvidia ]] && command -v nvidia-smi >/dev/null; then
                nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null || echo '    NVIDIA userspace query failed; review driver compatibility.'
            fi;;
        Wireless/network:0x8086:*) feature 'Intel wireless firmware' Detected linux-firmware-intel;;
        Wireless/network:0x14c3:*) feature 'MediaTek wireless firmware' Detected linux-firmware-mediatek;;
        Wireless/network:0x168c:*|Wireless/network:0x17cb:*) feature 'Qualcomm wireless firmware' Detected linux-firmware-atheros;;
        NVMe:*) if [[ $vm == none && ${nvme_checked:-0} == 0 ]]; then feature 'NVMe monitoring utility' Detected nvme-cli; nvme_checked=1; fi;;
        SATA:*) if [[ $vm == none && ${sata_checked:-0} == 0 ]]; then feature 'Drive monitoring utility' Detected smartmontools; sata_checked=1; fi;;
    esac
done
printf '\n=== Audio software ===\n'
if exists '/sys/class/sound/card[0-9]*'; then
    for p in pipewire pipewire-pulse wireplumber pulseaudio; do
        if pacman -Q "$p" >/dev/null 2>&1; then printf '  %s[installed]%s %s\n' "$green" "$reset" "$p"; installed_seen[$p]=1; fi
    done
    if command -v pactl >/dev/null; then
        pactl info 2>/dev/null | grep '^Server Name:' || echo '  Audio server not reachable in this session.'
    fi
    echo '  Existing audio stack retained; no automatic replacement.'
else
    echo '  No sound card exposed.'
fi
category=Optional
if [[ $vm == none ]]; then feature 'Firmware management utility' Detected fwupd; else echo '  Physical firmware and disk monitoring recommendations skipped; passthrough devices require manual review.'; fi
if (( battery )); then
    printf '\n=== Battery status ===\n'
    for d in /sys/class/power_supply/*; do
        [[ $(read_sys "$d/type") == Battery ]] || continue
        printf '  %s: %s%%, %s\n' "${d##*/}" "$(read_sys "$d/capacity")" "$(read_sys "$d/status")"
    done
fi
if [[ $vm != oracle || $mode == --details ]]; then
printf '\n=== Hardware sensors ===\n'
for d in /sys/class/hwmon/hwmon*; do
    printf '  %s: %s\n' "${d##*/}" "$(read_sys "$d/name")"
    for f in "$d"/fan*_input; do
        rpm=$(read_sys "$f")
        if [[ $rpm =~ ^[0-9]{1,8}$ ]] && (( 10#$rpm <= 20000 )); then
            printf '    %s: %s RPM (unverified)\n' "${f##*/}" "$rpm"
        else
            printf '    %s: suspicious/unavailable reading (%s); verify manually\n' "${f##*/}" "$rpm"
        fi
    done
done
if (( battery )) || [[ $mode == --details || $system_type != Desktop ]]; then
printf '\n=== Battery charge thresholds ===\n'
threshold_found=0
for d in /sys/class/power_supply/*; do
    for f in "$d"/charge_control_*_threshold; do threshold_found=1; printf '  %s: %s\n' "$f" "$(read_sys "$f")"; done
done
(( threshold_found )) || echo 'No charge thresholds exposed; firmware controls may still exist.'
fi
printf '\n=== Manufacturer-specific checks ===\n'
vendor_name=$(read_sys /sys/class/dmi/id/sys_vendor)
case "${vendor_name,,}" in
    *dell*) family=Dell; modules=(dell_laptop dell_wmi dell_smm_hwmon dell_ddv);;
    *asus*|*asustek*) family=ASUS; modules=(asus_wmi asus_nb_wmi hid_asus);;
    *lenovo*) family=Lenovo; modules=(thinkpad_acpi ideapad_laptop lenovo_wmi_hotkey_utilities);;
    *hewlett*|hp|hp\ inc.*) family=HP; modules=(hp_wmi hp_bioscfg);;
    *acer*) family=Acer; modules=(acer_wmi);;
    *micro-star*|*msi*) family=MSI; modules=(msi_wmi msi_ec msi_wmi_platform);;
    *) family=Other; modules=();;
esac
printf '  Manufacturer family: %s\n' "$family"
for module in "${modules[@]}"; do
    if [[ -d /sys/module/$module ]]; then
        printf '  Kernel module present: %s\n' "$module"
    fi
done
profile_found=0
for f in /sys/firmware/acpi/platform_profile /sys/class/platform-profile/*/profile; do
    [[ -r $f ]] || continue
    profile_found=1
    printf '  Thermal/platform profile: %s (%s)\n' "$(read_sys "$f")" "$f"
    choices=${f%/*}/profile_choices
    [[ $f == /sys/firmware/acpi/platform_profile ]] && choices=${f}_choices
    [[ ! -r $choices ]] || printf '    Available profiles: %s\n' "$(read_sys "$choices")"
done
(( profile_found )) || echo '  No readable platform profile exposed.'
for d in /sys/class/firmware-attributes/*; do
    printf '  Firmware attribute interface: %s\n' "${d##*/}"
done
for d in /sys/class/hwmon/hwmon*; do
    for f in "$d"/pwm[0-9]*; do
        [[ ${f##*/} =~ ^pwm[0-9]+$ ]] || continue
        printf '  Fan control interface exposed: %s (not modified)\n' "$f"
    done
done
echo '  Specialist packages require model/device compatibility verification.'
echo '  No manufacturer-specific packages or hardware settings are changed.'
fi
if [[ $mode == --details || $vm != oracle ]] || exists '/sys/class/leds/*/multi_index'; then
    printf '\n=== Additional hardware checks ===\n'
fi
probe 'Multicolor LED interface' '/sys/class/leds/*/multi_index'
for f in /sys/class/leds/*/multi_index; do
    printf '  LED: %s; channels: %s\n' "$(basename "${f%/*}")" "$(read_sys "$f")"
done
# 6. Specialist USB device identification (read-only).
printf '\n=== USB specialist device candidates ===\n'
fingerprint=0; rgb=0
for d in /sys/bus/usb/devices/*; do
    [[ -r $d/idVendor && -r $d/idProduct ]] || continue
    vid=$(read_sys "$d/idVendor"); pid=$(read_sys "$d/idProduct")
    product=$(read_sys "$d/product"); maker=$(read_sys "$d/manufacturer")
    description="${maker,,} ${product,,}"
    specialist=''
    case "$vid:$pid" in
        0b05:1939) specialist='ASUS AURA LED Controller (lighting controller)';;
        0b05:198c) specialist='ROG Gaming Display Aura Device (display lighting)';;
        0b05:879e) specialist='ROG STRIX LC (liquid cooler)';;
        0b05:1977) specialist='ROG SPATHA X (gaming mouse)';;
        0b05:1aae) specialist='ROG STRIX SCOPE II 96 WIRELESS (keyboard)';;
        0fd9:0084) specialist='Elgato Stream Deck Plus (control surface)';;
        0fd9:00c7) specialist='Elgato Wave XLR Dock MK.2 (audio peripheral)';;
    esac
    case "$vid:$pid" in 0b05:1939|0b05:198c) rgb=1;; esac
    if [[ -n $specialist ]]; then
        printf '  Recognised peripheral: %s:%s %s (software compatibility unverified)\n' "$vid" "$pid" "$specialist"
    fi
    case "$description" in
        *fingerprint*|*finger\ print*|*biometric*)
            printf '  Fingerprint candidate: %s:%s %s %s\n' "$vid" "$pid" "$maker" "$product"; fingerprint=1;;
        *) case "$vid" in
            138a|147e|27c6|1c7a|06cb)
                printf '  Possible biometric-vendor device: %s:%s %s %s (unconfirmed)\n' "$vid" "$pid" "$maker" "$product"; fingerprint=1;;
        esac;;
    esac
    case "$description" in
        *rgb*|*aura*|*mystic\ light*|*chroma*|*light\ controller*)
            rgb=1
            if [[ -z $specialist ]]; then printf '  Lighting candidate: %s:%s %s %s\n' "$vid" "$pid" "$maker" "$product"; fi;;
    esac
done
if (( fingerprint )); then
    echo '  Verify exact device ID against https://fprint.freedesktop.org/supported-devices.html before considering fprintd.'
else
    echo '  No USB fingerprint candidate identified; SPI/ACPI or unlabelled devices may exist.'
fi
if (( rgb )) || exists '/sys/class/leds/*/multi_index'; then
    echo '  Verify exact device compatibility before considering OpenRGB or vendor tools.'
else
    echo '  No labelled USB RGB candidate or standard multicolor interface identified.'
fi
echo '  Peripheral ID matches identify devices only; other candidate matching is heuristic. No specialist packages added automatically.'
if command -v rfkill >/dev/null; then rfkill list; fi
if [[ $mode == --details ]]; then
printf '\n=== Hardware inventory (for driver diagnosis) ===\n'
if command -v lspci >/dev/null; then lspci -nnk; else echo 'Install pciutils for PCI inventory.'; fi
if command -v lsusb >/dev/null; then lsusb; else echo 'Install usbutils for USB inventory.'; fi
fi
printf '\n=== Manual review ===\nRGB, fingerprint readers, GPU drivers, fan control, firmware and power profiles require further compatibility checks.\nA missing device may indicate a missing driver, not absent hardware.\nInstalled packages do not prove hardware is working.\n'
# 7. Summary and confirmed package installation.
if [[ $mode == --install || $mode == --optional ]]; then
    exec 1>&3 3>&-
    if [[ $mode == --install ]]; then echo '=== Select recommended packages ==='; else echo '=== Select optional packages ==='; fi
else
printf '\n=== Hardware summary ===\n'
printf 'Detected feature checks: %s\nUnknown/not detected checks (including hidden): %s\nPCI devices with bound driver: %s\nPCI devices without bound driver: %s\nUnique installed packages checked: %s\nMissing recommended packages: %s\nMissing optional packages: %s\n' "$detected" "$unknown" "$bound" "$unbound" "${#installed_seen[@]}" "${#recommended[@]}" "${#optional[@]}"
printf '\n=== Suggested missing packages ===\n'
if ((${#missing[@]} == 0)); then echo 'None identified.'; exit 0; fi
echo 'Recommended:'
if ((${#recommended[@]})); then printf '  %s\n' "${recommended[@]}"; else echo '  None'; fi
echo 'Optional:'
if ((${#optional[@]})); then printf '  %s\n' "${optional[@]}"; else echo '  None'; fi
fi
if [[ $mode == --install || $mode == --optional ]]; then
    if [[ $mode == --install ]]; then chosen=("${recommended[@]}"); else chosen=("${optional[@]}"); fi
    available=()
    for p in "${chosen[@]}"; do
        if pacman -Si "$p" >/dev/null 2>&1; then available+=("$p"); else echo "Skipping $p: not in local sync database"; fi
    done
    if ((${#available[@]} == 0)); then echo 'No available packages in this category.'; exit 0; fi
    package_description() {
        case "$1" in
            iw) echo 'Wi-Fi diagnostic utility';;
            upower) echo 'Battery and power monitoring';;
            acpi) echo 'Battery and ACPI information';;
            pavucontrol) echo 'Graphical audio controls';;
            vulkan-radeon) echo 'AMD Vulkan graphics support';;
            vulkan-intel) echo 'Intel Vulkan graphics support';;
            nvme-cli) echo 'NVMe drive diagnostics';;
            smartmontools) echo 'Drive health diagnostics';;
            fwupd) echo 'Supported device firmware updates (not applied automatically)';;
            amd-ucode|intel-ucode) echo 'CPU microcode updates';;
            brightnessctl) echo 'Screen and keyboard brightness controls';;
            bluez) echo 'Bluetooth protocol stack';;
            bluez-utils) echo 'Bluetooth command-line tools';;
            blueman) echo 'Graphical Bluetooth manager';;
            pciutils) echo 'PCI hardware inventory';;
            usbutils) echo 'USB hardware inventory';;
            v4l-utils) echo 'Video device diagnostics';;
            lm_sensors) echo 'Hardware sensor monitoring';;
            util-linux) echo 'System utilities including rfkill';;
            libinput) echo 'Input device support';;
            xf86-input-libinput) echo 'X11 input driver';;
            mesa) echo 'Open-source graphics userspace drivers';;
            linux-firmware-*) echo 'Device firmware files';;
            virtualbox-guest-utils) echo 'VirtualBox guest integration';;
            *) echo 'Hardware support utility';;
        esac
    }
    echo 'Select packages (comma or space separated numbers, all, or 0 to cancel):' 
    for i in "${!available[@]}"; do printf '  %d) %s - %s\n' "$((i+1))" "${available[i]}" "$(package_description "${available[i]}")"; done
    read -r -p 'Selection: ' selection || exit 0
    selected=(); declare -A picked=()
    if [[ $selection == all ]]; then selected=("${available[@]}")
    elif [[ $selection == 0 || -z $selection ]]; then echo "Installation cancelled."; exit 0
    else
        read -r -a numbers <<< "${selection//,/ }"
        for n in "${numbers[@]}"; do
            if [[ ! $n =~ ^[1-9][0-9]{0,5}$ ]] || (( n > ${#available[@]} )); then
                echo 'Invalid selection; nothing installed.'; exit 2
            fi
            if [[ ! ${picked[$n]+yes} ]]; then selected+=("${available[n-1]}"); picked[$n]=1; fi
        done
    fi
    ((${#selected[@]})) || exit 0
    printf 'Install these selected packages? %s [y/N] ' "${selected[*]}"
    read -r answer || exit 0
    if [[ $answer =~ ^[Yy]([Ee][Ss])?$ ]]; then
        sudo pacman -S --needed "${selected[@]}" || exit 1
        echo 'Installation complete.'
        for p in "${selected[@]}"; do
            if [[ $p == virtualbox-guest-utils ]]; then
                configure_vbox || exit 1
                break
            fi
        done
        for p in "${selected[@]}"; do
            if [[ $p == amd-ucode || $p == intel-ucode ]]; then
                echo 'Microcode may require boot configuration and a reboot.'
                break
            fi
        done
    else
        echo 'Installation cancelled.' 
    fi
else
    echo "Run $0 --menu for interactive options."
fi
