#!/usr/bin/env python3
# ==============================================================================
# Arrera Linux - Écran graphique de fin d'installation (Session Kiosque Cage)
# Remplace la page 'finished' native de Calamares par :
#   - Vue 1 : 3 boutons directs (Redémarrer, Éteindre, Ouvrir le terminal TTY)
#   - Vue 2 : Écran de retrait du support d'installation style Ubuntu (Entrée)
# ==============================================================================

import argparse
import re
import subprocess
import sys
import threading
from pathlib import Path

POWER_ACTION_FILE = Path("/run/arrera-power-action")
SETTINGS_CONF_PATH = Path("/etc/calamares/settings.conf")
SCRIPT_DIR = Path(__file__).resolve().parent

EDITIONS = {
    "arrera-home": {
        "name": "Arrera Blue Édition Home",
        "accent": "#3584e4",
        "accent_hover": "#1c71d8",
        "branding_dir": "arrera-home",
    },
    "arrera-education": {
        "name": "Arrera Blue Édition Éducation",
        "accent": "#21a48c",
        "accent_hover": "#188571",
        "branding_dir": "arrera-education",
    },
    "arrera-enterprise": {
        "name": "Arrera Blue Édition Entreprise",
        "accent": "#9141ac",
        "accent_hover": "#773390",
        "branding_dir": "arrera-enterprise",
    },
    "arrera-server": {
        "name": "Arrera Blue Édition Serveur",
        "accent": "#303030",
        "accent_hover": "#1a1a1a",
        "branding_dir": "arrera-server",
    },
    "arrera": {
        "name": "Arrera Blue",
        "accent": "#3584e4",
        "accent_hover": "#1c71d8",
        "branding_dir": "arrera",
    },
}


def detect_branding(override: str | None = None) -> dict:
    """Détecte l'édition active depuis /etc/calamares/settings.conf ou --edition."""
    key = None
    if override:
        normalized = override.strip().lower()
        if normalized in ("home", "default", "arrera-home"):
            key = "arrera-home"
        elif normalized in ("education", "edu", "arrera-education"):
            key = "arrera-education"
        elif normalized in ("enterprise", "ent", "pro", "arrera-enterprise"):
            key = "arrera-enterprise"
        elif normalized in ("server", "srv", "arrera-server"):
            key = "arrera-server"
        elif normalized in EDITIONS:
            key = normalized

    if key is None and SETTINGS_CONF_PATH.is_file():
        try:
            content = SETTINGS_CONF_PATH.read_text(encoding="utf-8", errors="ignore")
            match = re.search(r"^\s*branding\s*:\s*([A-Za-z0-9_-]+)", content, re.MULTILINE)
            if match:
                candidate = match.group(1).strip()
                if candidate in EDITIONS:
                    key = candidate
        except OSError:
            pass

    if key is None:
        for candidate in ("arrera-education", "arrera-enterprise", "arrera-server", "arrera-home"):
            if (Path("/usr/share/calamares/branding") / candidate).is_dir():
                key = candidate
                break

    theme = dict(EDITIONS.get(key or "arrera-home", EDITIONS["arrera-home"]))
    theme["logo_path"] = find_logo_path(theme["branding_dir"])
    return theme


def find_logo_path(branding_dir: str) -> str | None:
    """Recherche arrera-logo.png dans le système installé ou dans le dépôt local."""
    candidates = [
        Path("/usr/share/calamares/branding") / branding_dir / "arrera-logo.png",
        Path("/usr/share/calamares/branding/arrera/arrera-logo.png"),
        SCRIPT_DIR.parent / "branding" / branding_dir / "arrera-logo.png",
        SCRIPT_DIR.parent / "branding" / "arrera" / "arrera-logo.png",
    ]
    for path in candidates:
        if path.is_file():
            return str(path)
    return None


def eject_live_media_async() -> None:
    """Tente de déverrouiller/éjecter le support optique en arrière-plan."""
    def worker() -> None:
        for dev in ("/dev/sr0", "/dev/cdrom"):
            if Path(dev).exists():
                try:
                    subprocess.run(
                        ["eject", dev],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        timeout=4,
                        check=False,
                    )
                except Exception:
                    pass

    threading.Thread(target=worker, daemon=True).start()


def execute_power_action(action: str, demo: bool = False) -> None:
    """Enregistre /run/arrera-power-action ('reboot', 'poweroff' ou 'shell')."""
    if action not in ("reboot", "poweroff", "shell"):
        return

    if demo:
        print(f"[DEMO] Action demandée : {action} (aucune action réelle sur le système)")
        return

    try:
        POWER_ACTION_FILE.write_text(f"{action}\n", encoding="utf-8")
    except OSError:
        pass

    if action == "shell":
        # arrera-installer-kiosk.sh lira 'shell' en sortie de Cage pour ouvrir /bin/bash sur /dev/tty1
        return

    try:
        subprocess.Popen(
            ["systemctl", action],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError:
        try:
            subprocess.Popen(
                [action],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError:
            pass


def build_css(accent: str, accent_hover: str, gtk_major: int) -> bytes:
    """Génère le CSS adaptatif (compatible GTK 4 et GTK 3)."""
    css = f"""
    window, .finish-root {{
        background-color: #fafafa;
        color: #1e1e1e;
        font-family: 'Cantarell', 'Adwaita Sans', 'Ubuntu', sans-serif;
    }}
    .finish-page {{
        background-color: #fafafa;
    }}
    .finish-card {{
        background-color: #ffffff;
        border: 1px solid rgba(0, 0, 0, 0.09);
        border-radius: 18px;
        padding: 40px 44px;
        box-shadow: 0 8px 30px rgba(0, 0, 0, 0.08);
    }}
    .finish-title {{
        font-size: 26px;
        font-weight: 800;
        color: #1e1e1e;
    }}
    .finish-subtitle {{
        font-size: 14px;
        color: #5e5c64;
    }}
    .edition-pill {{
        background-color: rgba(0, 0, 0, 0.05);
        color: #3d3846;
        border-radius: 999px;
        padding: 5px 14px;
        font-size: 12px;
        font-weight: 700;
    }}
    button.btn-primary {{
        background-image: none;
        background-color: {accent};
        color: #ffffff;
        border: none;
        border-radius: 12px;
        padding: 14px 22px;
        font-size: 15px;
        font-weight: 700;
        box-shadow: 0 2px 8px rgba(0, 0, 0, 0.12);
    }}
    button.btn-primary:hover {{
        background-color: {accent_hover};
    }}
    button.btn-secondary {{
        background-image: none;
        background-color: #f6f5f4;
        color: #1e1e1e;
        border: 1px solid rgba(0, 0, 0, 0.14);
        border-radius: 12px;
        padding: 13px 20px;
        font-size: 14px;
        font-weight: 600;
    }}
    button.btn-secondary:hover {{
        background-color: #ebebea;
    }}
    button.btn-danger {{
        background-image: none;
        background-color: #f6f5f4;
        color: #a51d2d;
        border: 1px solid rgba(165, 29, 45, 0.28);
        border-radius: 12px;
        padding: 13px 20px;
        font-size: 14px;
        font-weight: 600;
    }}
    button.btn-danger:hover {{
        background-color: #fce9eb;
    }}

    /* Vue 2 : Retrait du support style Ubuntu */
    .media-page {{
        background-color: #161618;
        color: #ffffff;
    }}
    .media-title {{
        font-size: 24px;
        font-weight: 700;
        color: #ffffff;
    }}
    .media-subtitle {{
        font-size: 14px;
        color: #c0bfbc;
    }}
    .media-badge {{
        background-color: {accent};
        color: #ffffff;
        border-radius: 999px;
        padding: 6px 16px;
        font-size: 12px;
        font-weight: 700;
    }}
    button.btn-ghost-dark {{
        background-image: none;
        background-color: rgba(255, 255, 255, 0.10);
        color: #ffffff;
        border: 1px solid rgba(255, 255, 255, 0.22);
        border-radius: 10px;
        padding: 10px 18px;
        font-size: 13px;
        font-weight: 600;
    }}
    button.btn-ghost-dark:hover {{
        background-color: rgba(255, 255, 255, 0.18);
    }}
    """
    return css.encode("utf-8")


def run_gtk4(theme: dict, demo: bool = False) -> bool:
    """Lance l'interface graphique avec GTK 4."""
    try:
        import gi
        gi.require_version("Gtk", "4.0")
        from gi.repository import Gdk, Gio, Gtk
        if not Gtk.init_check():
            return False
    except Exception as exc:
        print(f"GTK 4 indisponible : {exc}", file=sys.stderr)
        return False

    class FinishApp(Gtk.Application):
        def __init__(self) -> None:
            super().__init__(
                application_id=None,
                flags=Gio.ApplicationFlags.NON_UNIQUE,
            )
            self.pending_action: str = "reboot"
            self.action_triggered: bool = False

        def do_activate(self) -> None:
            display = Gdk.Display.get_default()
            if display is None:
                return

            provider = Gtk.CssProvider()
            provider.load_from_data(build_css(theme["accent"], theme["accent_hover"], 4))
            Gtk.StyleContext.add_provider_for_display(
                display,
                provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
            )

            self.win = Gtk.ApplicationWindow(application=self)
            self.win.set_title(f"{theme['name']} — Installation terminée")
            self.win.set_default_size(1060, 680)
            self.win.add_css_class("finish-root")

            self.stack = Gtk.Stack()
            self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
            self.stack.set_transition_duration(220)
            self.stack.set_hexpand(True)
            self.stack.set_vexpand(True)
            self.win.set_child(self.stack)

            self.stack.add_named(self._build_finish_view(Gtk), "finish")
            self.stack.add_named(self._build_media_view(Gtk), "media")
            self.stack.set_visible_child_name("finish")

            key_ctrl = Gtk.EventControllerKey()
            key_ctrl.connect("key-pressed", self._on_key_pressed, Gdk)
            self.win.add_controller(key_ctrl)

            self.win.present()

        def _make_logo_widget(self, Gtk, size: int):
            if theme["logo_path"]:
                pic = Gtk.Picture.new_for_filename(theme["logo_path"])
                pic.set_can_shrink(True)
                pic.set_size_request(size, size)
                pic.set_halign(Gtk.Align.CENTER)
                pic.set_valign(Gtk.Align.CENTER)
                return pic
            icon = Gtk.Image.new_from_icon_name("emblem-ok-symbolic")
            icon.set_pixel_size(size)
            return icon

        def _build_finish_view(self, Gtk):
            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            outer.add_css_class("finish-page")
            outer.set_hexpand(True)
            outer.set_vexpand(True)

            center = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            center.set_halign(Gtk.Align.CENTER)
            center.set_valign(Gtk.Align.CENTER)
            center.set_hexpand(True)
            center.set_vexpand(True)
            center.set_margin_top(24)
            center.set_margin_bottom(24)
            center.set_margin_start(24)
            center.set_margin_end(24)

            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
            card.add_css_class("finish-card")
            card.set_size_request(540, -1)

            card.append(self._make_logo_widget(Gtk, 88))

            pill = Gtk.Label(label=theme["name"])
            pill.add_css_class("edition-pill")
            pill.set_halign(Gtk.Align.CENTER)
            card.append(pill)

            title = Gtk.Label(label="Installation terminée")
            title.add_css_class("finish-title")
            title.set_halign(Gtk.Align.CENTER)
            card.append(title)

            subtitle = Gtk.Label(
                label=f"{theme['name']} a été installé avec succès sur cet ordinateur.\n"
                      "Choisissez l'action à effectuer :"
            )
            subtitle.add_css_class("finish-subtitle")
            subtitle.set_justify(Gtk.Justification.CENTER)
            subtitle.set_wrap(True)
            subtitle.set_halign(Gtk.Align.CENTER)
            card.append(subtitle)

            buttons_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
            buttons_box.set_margin_top(12)

            btn_reboot = Gtk.Button(label="Redémarrer sur le nouveau système")
            btn_reboot.add_css_class("btn-primary")
            btn_reboot.connect("clicked", lambda _b: self._enter_media_view("reboot"))
            buttons_box.append(btn_reboot)

            btn_poweroff = Gtk.Button(label="Éteindre le système")
            btn_poweroff.add_css_class("btn-danger")
            btn_poweroff.connect("clicked", lambda _b: self._enter_media_view("poweroff"))
            buttons_box.append(btn_poweroff)

            btn_terminal = Gtk.Button(label="Ouvrir le terminal")
            btn_terminal.add_css_class("btn-secondary")
            btn_terminal.connect("clicked", lambda _b: self._open_tty_shell())
            buttons_box.append(btn_terminal)

            card.append(buttons_box)
            center.append(card)
            outer.append(center)
            return outer

        def _build_media_view(self, Gtk):
            page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            page.add_css_class("media-page")
            page.set_hexpand(True)
            page.set_vexpand(True)

            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20)
            box.set_halign(Gtk.Align.CENTER)
            box.set_valign(Gtk.Align.CENTER)
            box.set_hexpand(True)
            box.set_vexpand(True)
            box.set_margin_start(48)
            box.set_margin_end(48)

            box.append(self._make_logo_widget(Gtk, 96))

            badge = Gtk.Label(label=theme["name"])
            badge.add_css_class("media-badge")
            badge.set_halign(Gtk.Align.CENTER)
            box.append(badge)

            self.media_title_lbl = Gtk.Label(
                label="Veuillez retirer le disque d'installation, puis appuyez sur ENTRÉE"
            )
            self.media_title_lbl.add_css_class("media-title")
            self.media_title_lbl.set_justify(Gtk.Justification.CENTER)
            self.media_title_lbl.set_wrap(True)
            self.media_title_lbl.set_halign(Gtk.Align.CENTER)
            box.append(self.media_title_lbl)

            self.media_sub_lbl = Gtk.Label(
                label="Retirez votre clé USB ou votre support d'installation avant de continuer."
            )
            self.media_sub_lbl.add_css_class("media-subtitle")
            self.media_sub_lbl.set_justify(Gtk.Justification.CENTER)
            self.media_sub_lbl.set_wrap(True)
            self.media_sub_lbl.set_halign(Gtk.Align.CENTER)
            box.append(self.media_sub_lbl)

            action_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
            action_row.set_halign(Gtk.Align.CENTER)
            action_row.set_margin_top(16)

            btn_back = Gtk.Button(label="Retour")
            btn_back.add_css_class("btn-ghost-dark")
            btn_back.connect("clicked", lambda _b: self.stack.set_visible_child_name("finish"))
            action_row.append(btn_back)

            self.btn_confirm_power = Gtk.Button(label="Redémarrer maintenant (Entrée)")
            self.btn_confirm_power.add_css_class("btn-primary")
            self.btn_confirm_power.connect("clicked", lambda _b: self._confirm_power_action())
            action_row.append(self.btn_confirm_power)

            box.append(action_row)
            page.append(box)
            return page

        def _enter_media_view(self, action: str) -> None:
            self.pending_action = action
            if action == "poweroff":
                self.media_title_lbl.set_label(
                    "Veuillez retirer le disque d'installation, puis appuyez sur ENTRÉE pour éteindre"
                )
                self.btn_confirm_power.set_label("Éteindre maintenant (Entrée)")
            else:
                self.media_title_lbl.set_label(
                    "Veuillez retirer le disque d'installation, puis appuyez sur ENTRÉE"
                )
                self.btn_confirm_power.set_label("Redémarrer maintenant (Entrée)")

            eject_live_media_async()
            self.stack.set_visible_child_name("media")
            self.btn_confirm_power.grab_focus()

        def _open_tty_shell(self) -> None:
            if self.action_triggered:
                return
            self.action_triggered = True
            execute_power_action("shell", demo=demo)
            self.quit()

        def _confirm_power_action(self) -> None:
            if self.action_triggered:
                return
            self.action_triggered = True
            execute_power_action(self.pending_action, demo=demo)
            self.quit()

        def _on_key_pressed(self, _ctrl, keyval, _keycode, _state, Gdk) -> bool:
            if self.stack.get_visible_child_name() == "media":
                if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
                    self._confirm_power_action()
                    return True
                if keyval == Gdk.KEY_Escape:
                    self.stack.set_visible_child_name("finish")
                    return True
            return False

    try:
        app = FinishApp()
        app.run([])
        return True
    except Exception as exc:
        print(f"Erreur GTK 4 : {exc}", file=sys.stderr)
        return False


def run_gtk3(theme: dict, demo: bool = False) -> bool:
    """Fallback graphique GTK 3 (si GTK 4 est absent, ex. ISO minimale)."""
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gdk, GdkPixbuf, Gtk
        init_res = Gtk.init_check()
        init_ok = init_res[0] if isinstance(init_res, (tuple, list)) else bool(init_res)
        if not init_ok:
            return False
    except Exception as exc:
        print(f"GTK 3 indisponible : {exc}", file=sys.stderr)
        return False

    class FinishWindow3(Gtk.Window):
        def __init__(self) -> None:
            super().__init__(title=f"{theme['name']} — Installation terminée")
            self.set_default_size(1060, 680)
            self.set_position(Gtk.WindowPosition.CENTER)
            self.pending_action = "reboot"
            self.action_triggered = False

            provider = Gtk.CssProvider()
            provider.load_from_data(build_css(theme["accent"], theme["accent_hover"], 3))
            Gtk.StyleContext.add_provider_for_screen(
                Gdk.Screen.get_default(),
                provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
            )

            self.stack = Gtk.Stack()
            self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
            self.stack.set_transition_duration(220)
            self.add(self.stack)

            self.stack.add_named(self._build_finish_view(), "finish")
            self.stack.add_named(self._build_media_view(), "media")
            self.stack.set_visible_child_name("finish")

            self.connect("key-press-event", self._on_key_press)
            self.connect("destroy", Gtk.main_quit)

        def _make_logo_widget(self, size: int):
            if theme["logo_path"]:
                try:
                    pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(
                        theme["logo_path"], size, size, True
                    )
                    return Gtk.Image.new_from_pixbuf(pixbuf)
                except Exception:
                    pass
            return Gtk.Image.new_from_icon_name("emblem-ok-symbolic", Gtk.IconSize.DIALOG)

        def _build_finish_view(self):
            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            outer.get_style_context().add_class("finish-page")

            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
            card.get_style_context().add_class("finish-card")
            card.set_size_request(540, -1)
            card.set_halign(Gtk.Align.CENTER)
            card.set_valign(Gtk.Align.CENTER)

            card.pack_start(self._make_logo_widget(88), False, False, 0)

            pill = Gtk.Label(label=theme["name"])
            pill.get_style_context().add_class("edition-pill")
            pill.set_halign(Gtk.Align.CENTER)
            card.pack_start(pill, False, False, 0)

            title = Gtk.Label(label="Installation terminée")
            title.get_style_context().add_class("finish-title")
            card.pack_start(title, False, False, 0)

            subtitle = Gtk.Label(
                label=f"{theme['name']} a été installé avec succès sur cet ordinateur.\n"
                      "Choisissez l'action à effectuer :"
            )
            subtitle.get_style_context().add_class("finish-subtitle")
            subtitle.set_justify(Gtk.Justification.CENTER)
            subtitle.set_line_wrap(True)
            card.pack_start(subtitle, False, False, 0)

            buttons_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
            buttons_box.set_margin_top(12)

            btn_reboot = Gtk.Button(label="Redémarrer sur le nouveau système")
            btn_reboot.get_style_context().add_class("btn-primary")
            btn_reboot.connect("clicked", lambda _b: self._enter_media_view("reboot"))
            buttons_box.pack_start(btn_reboot, False, False, 0)

            btn_poweroff = Gtk.Button(label="Éteindre le système")
            btn_poweroff.get_style_context().add_class("btn-danger")
            btn_poweroff.connect("clicked", lambda _b: self._enter_media_view("poweroff"))
            buttons_box.pack_start(btn_poweroff, False, False, 0)

            btn_terminal = Gtk.Button(label="Ouvrir le terminal")
            btn_terminal.get_style_context().add_class("btn-secondary")
            btn_terminal.connect("clicked", lambda _b: self._open_tty_shell())
            buttons_box.pack_start(btn_terminal, False, False, 0)

            card.pack_start(buttons_box, False, False, 0)
            outer.pack_start(card, True, True, 24)
            return outer

        def _build_media_view(self):
            page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            page.get_style_context().add_class("media-page")

            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
            box.set_halign(Gtk.Align.CENTER)
            box.set_valign(Gtk.Align.CENTER)

            box.pack_start(self._make_logo_widget(96), False, False, 0)

            badge = Gtk.Label(label=theme["name"])
            badge.get_style_context().add_class("media-badge")
            badge.set_halign(Gtk.Align.CENTER)
            box.pack_start(badge, False, False, 0)

            self.media_title_lbl = Gtk.Label(
                label="Veuillez retirer le disque d'installation, puis appuyez sur ENTRÉE"
            )
            self.media_title_lbl.get_style_context().add_class("media-title")
            self.media_title_lbl.set_justify(Gtk.Justification.CENTER)
            self.media_title_lbl.set_line_wrap(True)
            box.pack_start(self.media_title_lbl, False, False, 0)

            sub = Gtk.Label(
                label="Retirez votre clé USB ou votre support d'installation avant de continuer."
            )
            sub.get_style_context().add_class("media-subtitle")
            sub.set_justify(Gtk.Justification.CENTER)
            sub.set_line_wrap(True)
            box.pack_start(sub, False, False, 0)

            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
            row.set_halign(Gtk.Align.CENTER)
            row.set_margin_top(16)

            btn_back = Gtk.Button(label="Retour")
            btn_back.get_style_context().add_class("btn-ghost-dark")
            btn_back.connect("clicked", lambda _b: self.stack.set_visible_child_name("finish"))
            row.pack_start(btn_back, False, False, 0)

            self.btn_confirm_power = Gtk.Button(label="Redémarrer maintenant (Entrée)")
            self.btn_confirm_power.get_style_context().add_class("btn-primary")
            self.btn_confirm_power.connect("clicked", lambda _b: self._confirm_power_action())
            row.pack_start(self.btn_confirm_power, False, False, 0)

            box.pack_start(row, False, False, 0)
            page.pack_start(box, True, True, 32)
            return page

        def _enter_media_view(self, action: str) -> None:
            self.pending_action = action
            if action == "poweroff":
                self.media_title_lbl.set_label(
                    "Veuillez retirer le disque d'installation, puis appuyez sur ENTRÉE pour éteindre"
                )
                self.btn_confirm_power.set_label("Éteindre maintenant (Entrée)")
            else:
                self.media_title_lbl.set_label(
                    "Veuillez retirer le disque d'installation, puis appuyez sur ENTRÉE"
                )
                self.btn_confirm_power.set_label("Redémarrer maintenant (Entrée)")

            eject_live_media_async()
            self.stack.set_visible_child_name("media")
            self.btn_confirm_power.grab_focus()

        def _open_tty_shell(self) -> None:
            if self.action_triggered:
                return
            self.action_triggered = True
            execute_power_action("shell", demo=demo)
            Gtk.main_quit()

        def _confirm_power_action(self) -> None:
            if self.action_triggered:
                return
            self.action_triggered = True
            execute_power_action(self.pending_action, demo=demo)
            Gtk.main_quit()

        def _on_key_press(self, _widget, event) -> bool:
            if self.stack.get_visible_child_name() == "media":
                if event.keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
                    self._confirm_power_action()
                    return True
                if event.keyval == Gdk.KEY_Escape:
                    self.stack.set_visible_child_name("finish")
                    return True
            return False

    win = FinishWindow3()
    win.show_all()
    Gtk.main()
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description="Arrera Linux - Écran graphique de fin d'installation")
    parser.add_argument("--edition", help="Forcer l'édition (home, education, enterprise, server)")
    parser.add_argument("--demo", action="store_true", help="Mode démonstration sans redémarrage ni extinction")
    args = parser.parse_args()

    theme = detect_branding(args.edition)

    if run_gtk4(theme, demo=args.demo):
        return 0
    if run_gtk3(theme, demo=args.demo):
        return 0

    print("Aucune interface GTK disponible pour arrera-finish-dialog.py.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
