#!/bin/bash
# ZentraOS Lite 1.0, de Ethan: crea desde cero una ISO instalable (máx. 1,5 GB).
# Base Ubuntu 24.04 LTS + XFCE.   Uso:  sudo bash construir-zentraos.sh
set -euo pipefail
umask 022

IDIOMA=es_ES.UTF-8   # México: es_MX.UTF-8
TECLADO=es           # Latinoamérica: latam
LIMITE=1500000000    # bytes

[ "$(id -u)" = 0 ] || { echo "Ejecútalo con sudo"; exit 1; }
T=${TRABAJO:-/var/tmp/zentraos-lite}
R=$T/rootfs
I=$T/iso
SALIDA=$PWD/ZentraOS-Lite-1.0-amd64.iso
M=http://archive.ubuntu.com/ubuntu
FONDO="/usr/share/backgrounds/zentraos/Predeterminados de ZentraOS/Aurora.jpg"

if grep -q " $R/" /proc/mounts; then echo "Quedan montajes de un intento anterior: reinicia y repite."; exit 1; fi
apt-get update
apt-get install -y debootstrap ubuntu-keyring squashfs-tools xorriso mtools grub-common \
  grub-pc-bin grub-efi-amd64-bin python3-numpy python3-pil wget
rm -rf "$T"
mkdir -p "$R" "$I/casper" "$I/boot/grub" "$I/.disk"
libre=$(df --output=avail -BG "$T" | tail -1 | tr -dc 0-9)
[ "$libre" -ge 12 ] || { echo "Necesitas 12 GB libres (hay $libre)"; exit 1; }

echo "== 1/4 Sistema base =="
debootstrap --arch=amd64 --variant=minbase --components=main,restricted,universe,multiverse noble "$R" "$M"

desmontar() {
  for m in dev/pts dev proc sys/firmware sys run; do
    if mountpoint -q "$R/$m"; then umount -l "$R/$m"; fi
  done
}
trap desmontar EXIT
mount -t proc proc "$R/proc"
mount -t sysfs sys "$R/sys"
if [ -d "$R/sys/firmware" ]; then mount -t tmpfs tmpfs "$R/sys/firmware"; fi
mount --bind /dev "$R/dev"
mount --bind /dev/pts "$R/dev/pts"
mount -t tmpfs tmpfs "$R/run"
mkdir -p "$R/run/systemd/resolve"
cp -L /etc/resolv.conf "$R/run/systemd/resolve/stub-resolv.conf"
rm -f "$R/etc/resolv.conf"
cp -L /etc/resolv.conf "$R/etc/resolv.conf"

dentro() {
  chroot "$R" /usr/bin/env -i HOME=/root PATH=/usr/sbin:/usr/bin:/sbin:/bin \
    LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive bash -euo pipefail -c "$1"
}

cat > "$R/etc/apt/sources.list" <<EOF
deb $M noble main restricted universe multiverse
deb $M noble-updates main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu noble-security main restricted universe multiverse
EOF
# Sin manuales ni traducciones de otros idiomas
cat > "$R/etc/dpkg/dpkg.cfg.d/zentraos-ligero" <<'EOF'
path-exclude=/usr/share/doc/*
path-include=/usr/share/doc/*/copyright
path-exclude=/usr/share/man/*
path-exclude=/usr/share/locale/*
path-include=/usr/share/locale/es*
path-include=/usr/share/locale/locale.alias
EOF
# Firefox oficial de Mozilla en .deb (sin snap, que ocupa mucho)
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1001\n\nPackage: snapd\nPin: release a=*\nPin-Priority: -10\n' > "$R/etc/apt/preferences.d/zentraos"
printf '#!/bin/sh\nexit 101\n' > "$R/usr/sbin/policy-rc.d"
chmod +x "$R/usr/sbin/policy-rc.d"
dentro 'apt-get update && apt-get install -y --no-install-recommends ca-certificates'
mkdir -p "$R/etc/apt/keyrings"
wget -qO "$R/etc/apt/keyrings/mozilla.asc" https://packages.mozilla.org/apt/repo-signing-key.gpg
echo "deb [signed-by=/etc/apt/keyrings/mozilla.asc] https://packages.mozilla.org/apt mozilla main" > "$R/etc/apt/sources.list.d/mozilla.list"

echo "== 2/4 Escritorio y programas =="
dentro '
echo "grub-pc grub-pc/install_devices_empty boolean true" | debconf-set-selections
echo "grub-efi-amd64 grub-efi/install_devices_empty boolean true" | debconf-set-selections
apt-get update
apt-get install -y --no-install-recommends \
  ubuntu-minimal linux-image-generic-hwe-24.04 linux-firmware firmware-sof-signed \
  intel-microcode amd64-microcode casper laptop-detect os-prober user-setup \
  systemd-resolved network-manager network-manager-gnome wpasupplicant wireless-regdb blueman \
  language-pack-es locales keyboard-configuration console-setup \
  xserver-xorg xinit x11-xserver-utils lightdm lightdm-gtk-greeter \
  xfce4-session xfwm4 xfce4-panel xfdesktop4 xfce4-settings xfconf thunar thunar-volman \
  xfce4-terminal xfce4-appfinder xfce4-notifyd xfce4-power-manager xfce4-screenshooter \
  xfce4-whiskermenu-plugin xfce4-pulseaudio-plugin mousepad ristretto atril galculator xarchiver \
  pipewire-audio pavucontrol arc-theme elementary-xfce-icon-theme fonts-ubuntu picom \
  gvfs udisks2 upower lxpolkit xdg-user-dirs xdg-utils sudo dbus-x11 \
  firefox firefox-l10n-es-es \
  calamares python3-pyqt5 squashfs-tools rsync dosfstools ntfs-3g parted \
  grub-pc grub-efi-amd64-bin grub-efi-amd64-signed shim-signed efibootmgr
'

echo "== 3/4 Personalización ZentraOS =="
mkdir -p "$R"/etc/{netplan,lightdm/lightdm.conf.d,lightdm/lightdm-gtk-greeter.conf.d,xdg/autostart,calamares/modules,calamares/branding/zentraos}
printf 'export USERNAME="zentra"\nexport USERFULLNAME="ZentraOS"\nexport HOST="zentraos"\nexport BUILD_SYSTEM="Ubuntu"\nexport FLAVOUR="ZentraOS"\n' > "$R/etc/casper.conf"
printf 'network:\n  version: 2\n  renderer: NetworkManager\n' > "$R/etc/netplan/01-network-manager.yaml"
chmod 600 "$R/etc/netplan/01-network-manager.yaml"
mkdir -p "$R/etc/NetworkManager/conf.d"
touch "$R/etc/NetworkManager/conf.d/10-globally-managed-devices.conf"
printf 'XKBMODEL="pc105"\nXKBLAYOUT="%s"\n' "$TECLADO" > "$R/etc/default/keyboard"
printf '[Seat:*]\nuser-session=xfce\n' > "$R/etc/lightdm/lightdm.conf.d/50-zentraos.conf"
printf '[Seat:*]\nautologin-user=zentra\nautologin-session=xfce\n' > "$R/etc/lightdm/lightdm.conf.d/50-zentraos-live.conf"
printf '[greeter]\nbackground=%s\ntheme-name=Arc\nicon-theme-name=elementary-xfce\n' "$FONDO" > "$R/etc/lightdm/lightdm-gtk-greeter.conf.d/50-zentraos.conf"

# Ventanas redondeadas, sombras y fundidos suaves
cat > "$R/etc/zentraos-picom.conf" <<'EOF'
backend = "xrender";
corner-radius = 10;
shadow = true;
shadow-radius = 14;
shadow-opacity = 0.3;
shadow-offset-x = -14;
shadow-offset-y = -10;
fading = true;
fade-in-step = 0.05;
fade-out-step = 0.05;
rounded-corners-exclude = [ "window_type = 'dock'", "window_type = 'desktop'" ];
shadow-exclude = [ "window_type = 'dock'", "window_type = 'desktop'", "_GTK_FRAME_EXTENTS@:c" ];
EOF

cat > "$R/usr/local/bin/zentraos-fondos" <<'FIN_APP'
#!/usr/bin/env python3
"""Fondo de pantalla de ZentraOS: categorías, vista previa y aplicar."""
import shutil
import subprocess
import sys
from pathlib import Path

from PyQt5.QtCore import QSize, Qt
from PyQt5.QtGui import QIcon, QImageReader, QPixmap
from PyQt5.QtWidgets import (QApplication, QFileDialog, QHBoxLayout, QLabel,
                             QListWidget, QListWidgetItem, QPushButton,
                             QVBoxLayout, QWidget)

SISTEMA = Path("/usr/share/backgrounds/zentraos")
PROPIOS = Path.home() / ".local/share/zentraos/mis-fondos"
MIOS = "Mis fondos"
CATEGORIAS = ["Predeterminados de ZentraOS", "Naturaleza", "Abstractos",
              "Minimalistas", "Frutiger Aero", MIOS]
TIPOS = {".jpg", ".jpeg", ".png", ".webp"}


def imagenes(categoria):
    carpeta = PROPIOS if categoria == MIOS else SISTEMA / categoria
    if not carpeta.is_dir():
        return []
    return sorted(p for p in carpeta.iterdir() if p.suffix.lower() in TIPOS)


def leer(ruta, ancho, alto):
    lector = QImageReader(str(ruta))
    tam = lector.size()
    if tam.isValid():
        lector.setScaledSize(tam.scaled(ancho, alto, Qt.AspectRatioMode.KeepAspectRatio))
    return QPixmap.fromImage(lector.read())


def salida(orden):
    return subprocess.run(orden, capture_output=True, text=True).stdout


def aplicar(ruta):
    """Pone el fondo en XFCE. Devuelve True si se aplicó."""
    base = ["xfconf-query", "-c", "xfce4-desktop"]
    claves = [c for c in salida(base + ["-l"]).split() if c.endswith("/last-image")]
    if not claves:  # primer arranque: xfdesktop aún no las ha creado
        lineas = salida(["xrandr", "--listactivemonitors"]).splitlines()[1:]
        claves = [f"/backdrop/screen0/monitor{x.split()[-1]}/workspace0/last-image"
                  for x in lineas if x.strip()]
    bien = bool(claves)
    for c in claves:
        estilo = c.replace("last-image", "image-style")
        subprocess.run(base + ["-p", estilo, "-n", "-t", "int", "-s", "5"])
        orden = base + ["-p", c, "-n", "-t", "string", "-s", str(ruta)]
        bien = subprocess.run(orden).returncode == 0 and bien
    return bien


class Ventana(QWidget):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("Fondo de pantalla")
        self.resize(940, 640)
        self.ruta = None

        self.categorias = QListWidget()
        self.categorias.addItems(CATEGORIAS)
        self.categorias.setFixedWidth(230)

        self.rejilla = QListWidget()
        self.rejilla.setViewMode(QListWidget.ViewMode.IconMode)
        self.rejilla.setResizeMode(QListWidget.ResizeMode.Adjust)
        self.rejilla.setMovement(QListWidget.Movement.Static)
        self.rejilla.setIconSize(QSize(192, 108))
        self.rejilla.setSpacing(8)

        self.previa = QLabel()
        self.previa.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.previa.setFixedHeight(270)
        self.estado = QLabel()
        anadir = QPushButton("Añadir imagen…")
        self.boton = QPushButton("Aplicar al escritorio")

        pie = QHBoxLayout()
        pie.addWidget(anadir)
        pie.addWidget(self.estado, 1)
        pie.addWidget(self.boton)
        derecha = QVBoxLayout()
        derecha.addWidget(self.previa)
        derecha.addWidget(self.rejilla, 1)
        derecha.addLayout(pie)
        todo = QHBoxLayout(self)
        todo.addWidget(self.categorias)
        todo.addLayout(derecha, 1)

        self.categorias.currentTextChanged.connect(self.mostrar)
        self.rejilla.currentItemChanged.connect(self.previsualizar)
        self.rejilla.itemDoubleClicked.connect(lambda _: self.poner())
        self.boton.clicked.connect(self.poner)
        anadir.clicked.connect(self.anadir)
        self.categorias.setCurrentRow(0)

    def mostrar(self, categoria):
        self.rejilla.clear()
        self.ruta = None
        self.boton.setEnabled(False)
        self.estado.clear()
        self.previa.setText("Elige un fondo para previsualizarlo")
        for ruta in imagenes(categoria):
            item = QListWidgetItem(QIcon(leer(ruta, 192, 108)), ruta.stem)
            item.setData(Qt.ItemDataRole.UserRole, str(ruta))
            self.rejilla.addItem(item)
        if not self.rejilla.count():
            self.previa.setText("No hay fondos aquí todavía. Pulsa «Añadir imagen…».")

    def previsualizar(self, item, _anterior=None):
        if item:
            self.ruta = item.data(Qt.ItemDataRole.UserRole)
            self.previa.setPixmap(leer(self.ruta, 480, 270))
            self.boton.setEnabled(True)
            self.estado.clear()

    def poner(self):
        if self.ruta:
            bien = aplicar(self.ruta)
            self.estado.setText("Fondo aplicado" if bien else "No se pudo aplicar en este escritorio")

    def anadir(self):
        rutas, _ = QFileDialog.getOpenFileNames(
            self, "Añadir imagen", str(Path.home()), "Imágenes (*.jpg *.jpeg *.png *.webp)")
        if rutas:
            PROPIOS.mkdir(parents=True, exist_ok=True)
            for r in rutas:
                shutil.copy2(r, PROPIOS / Path(r).name)
            self.categorias.setCurrentRow(CATEGORIAS.index(MIOS))
            self.mostrar(MIOS)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--aplicar":
        sys.exit(0 if aplicar(sys.argv[2]) else 1)
    app = QApplication(sys.argv)
    app.setDesktopFileName("zentraos-fondos")
    ventana = Ventana()
    ventana.show()
    sys.exit(app.exec_())
FIN_APP

cat > "$R/usr/local/bin/zentraos-sesion" <<'EOF'
#!/bin/sh
# Primer inicio: aplica el aspecto ZentraOS (una vez; luego manda el usuario).
marca="$HOME/.config/zentraos-configurado"
if [ ! -e "$marca" ]; then
  sleep 4
  poner() { xfconf-query -c "$1" -p "$2" -n -t "$3" -s "$4"; }
  poner xsettings /Net/ThemeName string Arc
  poner xsettings /Net/IconThemeName string elementary-xfce
  poner xsettings /Gtk/FontName string "Ubuntu 10"
  poner xfwm4 /general/theme string Arc
  poner xfwm4 /general/use_compositing bool false
  zentraos-fondos --aplicar "/usr/share/backgrounds/zentraos/Predeterminados de ZentraOS/Aurora.jpg"
  if grep -q boot=casper /proc/cmdline; then
    d=$(xdg-user-dir DESKTOP); mkdir -p "$d"
    cp /usr/share/applications/instalar-zentraos.desktop "$d/"
    chmod +x "$d/instalar-zentraos.desktop"
  fi
  mkdir -p "$HOME/.config" && touch "$marca"
  sleep 1
fi
exec picom --config /etc/zentraos-picom.conf
EOF

cat > "$R/usr/local/bin/zentraos-juegos" <<'EOF'
#!/bin/bash
# Instala las herramientas de juego y streaming (necesita Internet).
[ "$(id -u)" = 0 ] || exec sudo "$0"
dpkg --add-architecture i386
apt-get update
fallos=""
for p in steam-installer lutris gamemode mangohud obs-studio mesa-vulkan-drivers mesa-vulkan-drivers:i386; do
  apt-get install -y "$p" || fallos="$fallos $p"
done
[ -z "$fallos" ] && echo "Listo." || echo "No se pudo instalar:$fallos"
read -rp "Pulsa Intro para cerrar. "
EOF
chmod 755 "$R"/usr/local/bin/zentraos-{fondos,sesion,juegos}

acceso() {  # fichero nombre orden icono categorías
  printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nIcon=%s\nCategories=%s\n' \
    "$2" "$3" "$4" "$5" > "$R/usr/share/applications/$1.desktop"
}
acceso zentraos-fondos "Fondo de pantalla" zentraos-fondos preferences-desktop-wallpaper "XFCE;Settings;DesktopSettings;X-XFCE-SettingsDialog;X-XFCE-PersonalSettings;"
acceso zentraos-juegos "Instalar herramientas de juego" "xfce4-terminal -x zentraos-juegos" applications-games "Game;"
acceso instalar-zentraos "Instalar ZentraOS" "sudo -E calamares" system-software-install "System;"
rm -f "$R/usr/share/applications/calamares.desktop"
printf '[Desktop Entry]\nType=Application\nName=Sesión ZentraOS\nExec=zentraos-sesion\nOnlyShowIn=XFCE;\n' > "$R/etc/xdg/autostart/zentraos-sesion.desktop"

# --- Instalador (Calamares) ---
C=$R/etc/calamares
cat > "$C/settings.conf" <<'EOF'
---
modules-search: [ local ]
sequence:
  - show: [ welcome, locale, keyboard, partition, users, summary ]
  - exec: [ partition, mount, unpackfs, machineid, fstab, locale, keyboard, localecfg, users, displaymanager, networkcfg, hwclock, packages, shellprocess, initramfs, grubcfg, bootloader, umount ]
  - show: [ finished ]
branding: zentraos
prompt-install: true
dont-chroot: false
EOF
modulo() { cat > "$C/modules/$1.conf"; }
modulo welcome <<'EOF'
requirements:
  requiredStorage: 9
  requiredRam: 1.0
  check: [ storage, ram, root ]
  required: [ storage, ram, root ]
EOF
modulo locale <<'EOF'
region: "Europe"
zone: "Madrid"
EOF
modulo mount <<'EOF'
extraMounts:
  - { device: proc, fs: proc, mountPoint: /proc }
  - { device: sys, fs: sysfs, mountPoint: /sys }
  - { device: /dev, mountPoint: /dev, options: [ bind ] }
  - { device: tmpfs, fs: tmpfs, mountPoint: /run }
  - { device: /run/udev, mountPoint: /run/udev, options: [ bind ] }
  - { device: efivarfs, fs: efivarfs, mountPoint: /sys/firmware/efi/efivars, efi: true }
EOF
modulo unpackfs <<'EOF'
unpack:
  - { source: /cdrom/casper/filesystem.squashfs, sourcefs: squashfs, destination: "" }
EOF
modulo users <<'EOF'
defaultGroups: [ sudo, adm, cdrom, audio, video, plugdev, netdev, lpadmin ]
sudoersGroup: sudo
setRootPassword: false
EOF
modulo displaymanager <<'EOF'
displaymanagers: [ lightdm ]
basicSetup: false
defaultDesktopEnvironment: { executable: startxfce4, desktopFile: xfce }
EOF
modulo packages <<'EOF'
backend: apt
update_db: false
operations:
  - remove: [ casper, calamares ]
EOF
modulo shellprocess <<'EOF'
dontChroot: false
script:
  - "-rm -f /etc/lightdm/lightdm.conf.d/50-zentraos-live.conf /usr/share/applications/instalar-zentraos.desktop"
EOF
modulo initramfs <<'EOF'
kernel: "all"
EOF
modulo grubcfg <<'EOF'
overwrite: false
keepDistributor: true
defaults:
  GRUB_TIMEOUT: 5
EOF
modulo bootloader <<'EOF'
efiBootLoader: "grub"
kernel: "/vmlinuz"
img: "/initrd.img"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootMgr: "efibootmgr"
efiBootloaderId: "ubuntu"
installEFIFallback: true
EOF
modulo finished <<'EOF'
restartNowMode: user-checked
restartNowCommand: "systemctl reboot"
EOF
cat > "$C/branding/zentraos/branding.desc" <<'EOF'
---
componentName: zentraos
welcomeStyleCalamares: true
strings:
  productName: ZentraOS
  shortProductName: ZentraOS
  version: "1.0"
  shortVersion: "1.0"
  versionedName: ZentraOS Lite 1.0
  shortVersionedName: ZentraOS 1.0
  bootloaderEntryName: ZentraOS
images:
  productLogo: logo.png
  productIcon: logo.png
  productWelcome: logo.png
slideshow: [ "logo.png" ]
style:
  SidebarBackground: "#1c2a3a"
  SidebarText: "#ffffff"
  SidebarTextCurrent: "#ffffff"
  SidebarBackgroundCurrent: "#1f8fd1"
EOF
sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="ZentraOS Lite 1.0"/' "$R/usr/lib/os-release"
sed -i 's/^DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION="ZentraOS Lite 1.0"/' "$R/etc/lsb-release"

cat > "$T/fondos.py" <<'FIN_FONDOS'
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H = 1920, 1080
rng = np.random.default_rng(7)
salida, logo = Path(sys.argv[1]), Path(sys.argv[2])

def rgb(h):
    return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))

def degradado(*colores):
    p, y = np.linspace(0, 1, len(colores)), np.linspace(0, 1, H)
    c = np.array([rgb(x) for x in colores])
    col = np.stack([np.interp(y, p, c[:, k]) for k in range(3)], 1)
    return Image.fromarray(np.repeat(col[:, None, :], W, 1).astype(np.uint8)).convert("RGBA")

def capa(img, pintar, borroso=0, base=(255, 255, 255)):
    # fondo transparente del mismo tono: el desenfoque no deja halos oscuros
    l = Image.new("RGBA", (W, H), base+(0,))
    pintar(ImageDraw.Draw(l))
    if borroso:
        l = l.filter(ImageFilter.GaussianBlur(borroso))
    img.alpha_composite(l)

def disco(img, x, y, r, color, a=255, borroso=0):
    capa(img, lambda d: d.ellipse((x-r, y-r, x+r, y+r), fill=rgb(color)+(a,)), borroso, rgb(color))

def forma(img, x, y, color, a):
    puntos = list(zip(x.tolist(), y.tolist())) + [(W, H), (0, H)]
    capa(img, lambda d: d.polygon(puntos, fill=rgb(color)+(a,)))

def monte(img, base, alto, color, a=255):
    x = np.arange(0, W+9, 8)
    y = np.full(x.shape, float(base))
    for k, n in enumerate((5, 11, 26)):
        y += np.interp(x, np.linspace(0, W+8, n), rng.uniform(-1, 1, n)) * alto / 2.4**k
    forma(img, x, y, color, a)

def onda(img, base, amp, fase, color, a):
    x = np.arange(0, W+9, 8)
    forma(img, x, base + amp*np.sin(x/310+fase) + amp*.35*np.sin(x/140+fase*2), color, a)

def burbuja(img, x, y, r):
    capa(img, lambda d: d.ellipse((x-r, y-r, x+r, y+r), fill=(200, 240, 255, 30),
                                  outline=(235, 252, 255, 180), width=max(2, r//30)))
    capa(img, lambda d: d.ellipse((x-r*.62, y-r*.7, x-r*.1, y-r*.3), fill=(255, 255, 255, 210)), max(2, r//14))
    capa(img, lambda d: d.arc((x-r*.82, y-r*.82, x+r*.82, y+r*.82), 20, 105,
                              fill=(255, 255, 255, 160), width=max(2, r//12)), max(1, r//30))

def burbujas(img, n, rmin, rmax):
    for _ in range(n):
        burbuja(img, int(rng.integers(0, W)), int(rng.integers(0, H)), int(rng.integers(rmin, rmax)))

def nubes(img, n, y0, y1):
    def pintar(d):
        for _ in range(n):
            cx, cy = rng.integers(0, W), rng.integers(y0, y1)
            for _ in range(24):
                x, y, r = cx+rng.normal(0, 100), cy+rng.normal(0, 18), rng.integers(22, 68)
                d.ellipse((x-r, y-r*.7, x+r, y+r*.7), fill=(255, 255, 255, 185))
    capa(img, pintar, 16)

def guardar(img, categoria, nombre):
    d = salida / categoria
    d.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(d / f"{nombre}.jpg", quality=88, optimize=True)

C = "Predeterminados de ZentraOS"
for nombre, cielo, luces in (("Aurora", ("0b1f3a", "0f4c75", "1b7fa8"), ("2ee6c5", "4f8cff", "8a5cf6")),
                             ("Noche", ("04060d", "0c1530", "17254a"), ("3b5bdb", "7048e8", "1098ad"))):
    im = degradado(*cielo)
    for i, c in enumerate(luces):
        disco(im, 350+i*600, 330+(i % 2)*160, 340, c, 120, 170)
    for i, c in enumerate(luces):
        onda(im, 720+i*100, 70, i*1.7, c, 70)
    guardar(im, C, nombre)

im = degradado("27365f", "d97b66", "ffd8a0")
disco(im, 1330, 560, 190, "fff1c9", 90, 70)
disco(im, 1330, 560, 95, "fff6dc")
for base, alto, c in ((600, 170, "a56d86"), (700, 160, "74507a"), (820, 130, "463766"), (940, 90, "241f45")):
    monte(im, base, alto, c)
guardar(im, "Naturaleza", "Montañas al amanecer")
im = degradado("a9d6ea", "e6f3ee", "f6f8ee")
for base, alto, c in ((560, 130, "a9c9b5"), (680, 110, "76a98b"), (800, 100, "4c8566"), (940, 80, "285844")):
    monte(im, base, alto, c)
guardar(im, "Naturaleza", "Valle en calma")

im = degradado("150d38", "35175f", "0d2b57")
for i, c in enumerate(("ff5c8a", "ff9f45", "8a5cf6", "27c4c4", "3b82f6")):
    onda(im, 330+i*150, 120, i*1.3, c, 150)
guardar(im, "Abstractos", "Ondas")
im = degradado("101828", "1d2939")
for c in ("f43f5e", "f59e0b", "10b981", "3b82f6", "8b5cf6", "06b6d4"):
    disco(im, int(rng.integers(150, W-150)), int(rng.integers(150, H-150)), int(rng.integers(200, 380)), c, 150, 110)
guardar(im, "Abstractos", "Orbes")

im = degradado("e9eef2", "dfe7ee")
disco(im, 960, 520, 150, "2b7bbb")
capa(im, lambda d: d.rectangle((0, 670, W, 1080), fill=rgb("d3dde6")+(255,)))
guardar(im, "Minimalistas", "Horizonte")
im = degradado("22303c", "22303c")
capa(im, lambda d: d.ellipse((710, 290, 1210, 790), outline=rgb("5ec2d9")+(255,), width=5))
guardar(im, "Minimalistas", "Círculo")

A = "Frutiger Aero"
im = degradado("b9f1ff", "0d93d8", "033a70")
for x in (200, 620, 1080, 1500):
    capa(im, lambda d: d.polygon([(x, 0), (x+130, 0), (x+480, H), (x+170, H)], fill=(220, 250, 255, 45)), 40)
burbujas(im, 34, 18, 105)
guardar(im, A, "Agua y burbujas")
im = degradado("0862c9", "4aaef5", "d9f3ff")
disco(im, 1520, 220, 260, "ffffff", 110, 110)
disco(im, 1520, 220, 70, "ffffff", 255, 8)
nubes(im, 9, 330, 860)
guardar(im, A, "Cielo azul")
im = degradado("1577d6", "7cc9f7", "e4f7ff")
nubes(im, 6, 140, 480)
for base, alto, c in ((700, 90, "8fd14f"), (810, 110, "5cb531"), (940, 90, "2f8f23")):
    monte(im, base, alto, c)
burbujas(im, 7, 30, 75)
guardar(im, A, "Naturaleza verde")
im = degradado("086aae", "6fd0ee", "dafaff")
for x, y, w, h, giro in ((250, 240, 540, 610, 12), (740, 160, 470, 730, -8), (1190, 300, 500, 560, 6)):
    l = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    d.rounded_rectangle((x, y, x+w, y+h), 48, fill=(255, 255, 255, 55), outline=(255, 255, 255, 210), width=3)
    d.polygon([(x+24, y+24), (x+w-24, y+24), (x+24, y+h*.55)], fill=(255, 255, 255, 60))
    im.alpha_composite(l.rotate(giro, resample=Image.BICUBIC, center=(x+w/2, y+h/2)))
guardar(im, A, "Cristal y reflejos")
im = degradado("00153a", "0567b4", "58dcff")
disco(im, 1420, 380, 330, "9ff0ff", 80, 90)
for r in (250, 200, 130):
    capa(im, lambda d: d.ellipse((1420-r, 380-250, 1420+r, 380+250), outline=(220, 250, 255, 120), width=2))
    capa(im, lambda d: d.ellipse((1420-250, 380-r, 1420+250, 380+r), outline=(220, 250, 255, 90), width=2))
for dy, a, ancho in ((0, 230, 5), (70, 120, 26), (170, 80, 60)):
    capa(im, lambda d: d.arc((-500, 470+dy, W+600, 2100+dy), 195, 345, fill=(200, 248, 255, a), width=ancho),
         1 if ancho < 10 else 9)
burbujas(im, 9, 14, 48)
guardar(im, A, "Tecnología 2000")

s = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
d = ImageDraw.Draw(s)
d.rounded_rectangle((16, 16, 496, 496), 110, fill=rgb("1f8fd1")+(255,))
d.polygon([(140, 130), (380, 130), (380, 190), (230, 322), (380, 322), (380, 382),
           (132, 382), (132, 322), (282, 190), (140, 190)], fill=(255, 255, 255, 255))
logo.parent.mkdir(parents=True, exist_ok=True)
s.save(logo)
FIN_FONDOS
python3 "$T/fondos.py" "$R/usr/share/backgrounds/zentraos" "$C/branding/zentraos/logo.png"

dentro '
locale-gen '"$IDIOMA"'
update-locale LANG='"$IDIOMA"'
# Firmware de servidores y placas ARM: un PC normal no lo usa
cd /usr/lib/firmware
rm -rf netronome mellanox liquidio qed bnx2x cxgb3 cxgb4 cavium qcom amlogic rockchip imx nxp ti-connectivity mrvl/prestera
x=/etc/xdg/xfce4
mkdir -p $x/xfconf/xfce-perchannel-xml
if [ -f $x/panel/default.xml ]; then
  sed "s/\"applicationsmenu\"/\"whiskermenu\"/" $x/panel/default.xml > $x/xfconf/xfce-perchannel-xml/xfce4-panel.xml
fi
echo COMPRESS=xz > /etc/initramfs-tools/conf.d/zentraos
update-initramfs -u -k all
apt-get clean
'
desmontar
rm -rf "$R/usr/sbin/policy-rc.d" "$R"/tmp/* "$R"/var/lib/apt/lists/* "$R"/var/cache/apt/*.bin
ln -sf ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"
: > "$R/etc/machine-id"

echo "== 4/4 Creando la ISO =="
cp "$(ls "$R"/boot/vmlinuz-* | sort -V | tail -1)" "$I/casper/vmlinuz"
cp "$(ls "$R"/boot/initrd.img-* | sort -V | tail -1)" "$I/casper/initrd"
echo "ZentraOS Lite 1.0 - amd64" > "$I/.disk/info"
K="boot=casper locale=$IDIOMA keyboard-configuration/layoutcode=$TECLADO console-setup/layoutcode=$TECLADO"
cat > "$I/boot/grub/grub.cfg" <<EOF
set default=0
set timeout=5
search --no-floppy --set=root --file /casper/vmlinuz
menuentry "Probar o instalar ZentraOS" {
  linux /casper/vmlinuz $K quiet ---
  initrd /casper/initrd
}
menuentry "ZentraOS (modo compatible)" {
  linux /casper/vmlinuz $K nomodeset ---
  initrd /casper/initrd
}
EOF

empaquetar() {
  rm -f "$I/casper/filesystem.squashfs" "$SALIDA"
  mksquashfs "$R" "$I/casper/filesystem.squashfs" -noappend -comp xz -b 1M -Xbcj x86 \
    -wildcards -e 'boot/initrd.img-*'
  du -sx --block-size=1 "$R" | cut -f1 > "$I/casper/filesystem.size"
  grub-mkrescue -o "$SALIDA" "$I"
  TAM=$(stat -c %s "$SALIDA")
}
empaquetar
if [ "$TAM" -gt "$LIMITE" ]; then
  echo "Pasa de 1,5 GB: quito el firmware de NVIDIA y empaqueto otra vez"
  rm -rf "$R/usr/lib/firmware/nvidia"
  empaquetar
fi
sha256sum "${SALIDA##*/}" > "$SALIDA.sha256"
if [ -n "${SUDO_USER:-}" ]; then chown "$SUDO_USER:" "$SALIDA" "$SALIDA.sha256"; fi
echo "ISO creada: $SALIDA ($((TAM / 1000000)) MB)"
if [ "$TAM" -gt "$LIMITE" ]; then echo "AVISO: sigue por encima de 1,5 GB"; fi
