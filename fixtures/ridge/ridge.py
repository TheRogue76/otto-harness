#!/usr/bin/env python3
"""Ridge, the made-up trail guide of the pictures, as a GNOME app: python3 ridge.py

Needs GTK 4, libadwaita 1.5 or later, PyGObject and pycairo. The scenes and climbs are drawn with
the same numbers as Ridge.swift's.
"""

import math
from dataclasses import dataclass

import cairo
import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, GLib, Graphene, Gtk


@dataclass(frozen=True)
class Trail:
    """A made-up trail, with the colours of its scene."""

    id: int
    name: str
    place: str
    km: float
    climb: int
    hours: str
    sky: tuple
    hills: tuple
    sun: int
    sun_at: tuple
    stars: bool = False


TRAILS = [
    Trail(1, "Lantern Ridge", "Evening light, open crest", 12.4, 840, "4 h 30", (0x3B1E5E, 0xB8417A, 0xFF9A62, 0xFFD9A0), (0xC46A86, 0x8E4478, 0x5A2B62, 0x2C1640), 0xFFF0C2, (0.68, 0.52)),
    Trail(2, "Two Lakes", "Pine woods, still water", 8.1, 310, "2 h 45", (0x2E8BA8, 0x7CC7C9, 0xD9F0DC), (0x8CC2B4, 0x4F9A92, 0x23696C, 0x0E3D45), 0xFFFBE6, (0.3, 0.34)),
    Trail(3, "North Star Hut", "Overnight, bring a lamp", 17.9, 1260, "7 h 10", (0x070B24, 0x14235A, 0x3A4F94), (0x34468A, 0x202E66, 0x131C46, 0x070B22), 0xF4F1DC, (0.76, 0.24), True),
    Trail(4, "Heron Pass", "Meadows to the saddle", 14.6, 920, "5 h 15", (0x3C78D8, 0x8FBDF2, 0xE9F3FB), (0x9DB9D6, 0x6E9A8C, 0x3F7352, 0x1C4430), 0xFFFFFF, (0.22, 0.26)),
    Trail(5, "Copper Gorge", "Red rock, early start", 9.7, 560, "3 h 40", (0xE8785A, 0xF7B77E, 0xFCE8C4), (0xDD8A62, 0xB5583E, 0x7A3029, 0x3E1518), 0xFFF6DC, (0.55, 0.38)),
]
FIRST = TRAILS[3]

CSS = """
.scene { border-radius: 18px; }
.thumb { border-radius: 9px; }
.trails row { border-radius: 12px; padding: 6px; margin: 2px 8px; }
.over { color: white; text-shadow: 0 1px 8px rgba(0, 0, 0, 0.4); }
.over .name { font-size: 34px; font-weight: 800; }
.over .place { font-size: 15px; font-weight: 500; }
.figure { font-size: 21px; font-weight: 800; }
.stat { padding: 12px 16px; }
.climb { padding: 12px 16px 0 16px; }
"""


def rgb(value):
    """A colour's red, green and blue, from 0 to 1."""
    return tuple((value >> shift & 255) / 255 for shift in (16, 8, 0))


def height(x, seed):
    """The height of a trail's line of hills, from 0 to 1."""
    a = math.sin(x * 5.1 + seed * 2.3) * 0.5 + math.sin(x * 11.7 + seed * 5.9) * 0.27
    a += math.sin(x * 23.3 + seed * 1.7) * 0.13 + math.sin(x * 51 + seed * 8.1) * 0.05
    return (a + 0.95) / 1.9


def crest(x, seed):
    """The height of a sharp crest, from 0 to 1."""
    def fold(v):
        return 1 - abs(math.sin(v))
    a = fold(x * 2.9 + seed * 1.3) * 0.56 + fold(x * 6.7 + seed * 2.9) * 0.25
    a += fold(x * 15.1 + seed * 4.1) * 0.12 + fold(x * 37 + seed) * 0.07
    return min(1, a * 1.25)


def gradient(shape, stops):
    """Fills a gradient with evenly spaced stops, each a colour and its opacity."""
    for index, (colour, alpha) in enumerate(stops):
        shape.add_color_stop_rgba(index / (len(stops) - 1), *rgb(colour), alpha)
    return shape


def disc(c, x, y, radius):
    """Adds a circle to the path."""
    c.new_sub_path()
    c.arc(x, y, radius, 0, 2 * math.pi)


def draw_scene(c, w, h, trail):
    """Draws a landscape in a trail's colours."""
    c.set_source(gradient(cairo.LinearGradient(0, 0, 0, h * 0.8), [(s, 1) for s in trail.sky]))
    c.paint()
    if trail.stars:
        for i in range(90):
            x = abs(math.fmod(math.sin(i * 12.9898) * 43758.5453, 1)) * w
            y = abs(math.fmod(math.sin(i * 78.233) * 12543.123, 1)) * h * 0.55
            r = 0.6 + (i % 4) * 0.35
            disc(c, x + r, y + r, r)
            c.set_source_rgba(1, 1, 1, 0.45 + (i % 3) * 0.2)
            c.fill()
    r, px, py = min(w, h) * 0.085, trail.sun_at[0] * w, trail.sun_at[1] * h
    disc(c, px, py, r * 4)
    c.set_source(gradient(cairo.RadialGradient(px, py, r, px, py, r * 4), [(trail.sun, 0.55), (trail.sun, 0)]))
    c.fill()
    disc(c, px, py, r)
    c.set_source_rgb(*rgb(trail.sun))
    c.fill()
    for i, colour in enumerate(trail.hills):
        base, amp, seed = h * (0.50 + 0.135 * i), h * (0.30 - 0.05 * i), trail.id * 7 + i * 3
        reach = 0.75 + 0.2 * i
        shape = crest if i < 2 else height
        c.move_to(0, h)
        for step in range(int(w * 2) + 5):
            x = step / 2
            c.line_to(x, base + amp * (0.55 - shape(x / w * reach, seed)))
        c.line_to(w + 2, h)
        c.close_path()
        below = trail.hills[i + 1] if i + 1 < len(trail.hills) else colour
        c.set_source(gradient(cairo.LinearGradient(0, base - amp * 0.4, 0, h * 1.15), [(colour, 1), (below, 0.92)]))
        c.fill()
    k = 0.0
    c.set_source_rgb(*rgb(trail.hills[-1]))
    while k < w:
        y = base + amp * (0.55 - height(k / w * reach, seed))
        s = h * (0.05 + 0.05 * abs(math.sin(k * 1.7)))
        for level in range(3):
            ly, lw = y - s * (0.25 + 0.3 * level), s * (0.24 - 0.06 * level)
            c.move_to(k - lw, ly + s * 0.35)
            c.line_to(k, ly - s * 0.22)
            c.line_to(k + lw, ly + s * 0.35)
            c.close_path()
            c.fill()
        k += h * (0.03 + 0.045 * abs(math.cos(k * 0.9)))


def draw_climb(c, w, h, trail, progress):
    """Draws the climb of a trail as a filled line, with how far the hike has come."""
    def at(u):
        return u * w, h * (0.96 - 0.86 * (0.12 + 0.2 * u + 0.68 * height(u * 1.1, trail.id * 3.1)))
    tint = trail.hills[2]
    for i in range(161):
        c.line_to(*at(i / 160))
    line = c.copy_path()
    c.line_to(w, h)
    c.line_to(0, h)
    c.close_path()
    c.set_source(gradient(cairo.LinearGradient(0, 0, 0, h), [(tint, 0.45), (tint, 0.04)]))
    c.fill()
    c.append_path(line)
    c.set_source_rgb(*rgb(tint))
    c.set_line_width(3)
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    c.stroke()
    if progress > 0:
        x, y = at(progress)
        for radius, colour in ((9, 0xFFFFFF), (6, tint)):
            disc(c, x, y, radius)
            c.set_source_rgb(*rgb(colour))
            c.fill()


class Drawing(Gtk.Widget):
    """A widget that shows what a function draws, as sharp as the screen is."""

    def __init__(self, draw, label, **properties):
        super().__init__(accessible_role=Gtk.AccessibleRole.IMG, overflow=Gtk.Overflow.HIDDEN, **properties)
        self._draw, self._texture, self._made = draw, None, None
        self.name(label)

    def name(self, label):
        """Says what the drawing is of."""
        self.update_property([Gtk.AccessibleProperty.LABEL], [label])

    def redraw(self):
        """Draws again."""
        self._made = None
        self.queue_draw()

    def do_snapshot(self, snapshot):
        w, h, scale = self.get_width(), self.get_height(), self.get_scale_factor()
        if w <= 0 or h <= 0:
            return
        if self._made != (w, h, scale):
            surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, w * scale, h * scale)
            surface.set_device_scale(scale, scale)
            self._draw(cairo.Context(surface), w, h)
            surface.flush()
            self._texture = Gdk.MemoryTexture.new(
                w * scale, h * scale, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, GLib.Bytes.new(bytes(surface.get_data())), surface.get_stride()
            )
            self._made = (w, h, scale)
        snapshot.append_texture(self._texture, Graphene.Rect().init(0, 0, w, h))


def text(value, *classes, **properties):
    """A label in the given style."""
    return Gtk.Label(label=value, xalign=0, css_classes=list(classes), **properties)


class Window(Adw.ApplicationWindow):
    """The trails at the left, and the chosen one's scene, figures, climb and button."""

    def __init__(self, app):
        super().__init__(application=app, title="Ridge", default_width=900, default_height=640)
        self.trail, self.hiking, self.progress, self.tick = FIRST, False, 0.0, 0
        self.accent = Gtk.CssProvider()
        Gtk.StyleContext.add_provider_for_display(self.get_display(), self.accent, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1)
        self.set_content(Adw.NavigationSplitView(
            sidebar=Adw.NavigationPage(title="Trails", child=self.sidebar()), content=Adw.NavigationPage(title="Ridge", child=self.detail()),
            min_sidebar_width=236, max_sidebar_width=236,
        ))
        self.list.select_row(self.list.get_row_at_index(TRAILS.index(FIRST)))
        self.show(FIRST)

    def sidebar(self):
        """The list of trails."""
        self.list = Gtk.ListBox(css_classes=["navigation-sidebar", "trails"])
        for trail in TRAILS:
            words = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1, valign=Gtk.Align.CENTER)
            words.append(text(trail.name, "heading"))
            words.append(text(f"{trail.km:.1f} km", "caption", "dim-label"))
            box = Gtk.Box(spacing=12)
            box.append(Drawing(lambda c, w, h, t=trail: draw_scene(c, w, h, t), f"Scene of {trail.name}", width_request=60, height_request=45, css_classes=["thumb"]))
            box.append(words)
            row = Gtk.ListBoxRow(child=box)
            row.update_property([Gtk.AccessibleProperty.LABEL], [trail.name])
            self.list.append(row)
        self.list.connect("row-selected", lambda _, row: row and self.show(TRAILS[row.get_index()]))
        view = Adw.ToolbarView(content=self.list)
        view.add_top_bar(Adw.HeaderBar())
        return view

    def detail(self):
        """The chosen trail."""
        self.scene = Drawing(lambda c, w, h: draw_scene(c, w, h, self.trail), "", height_request=262, hexpand=True, css_classes=["scene"])
        self.name, self.place = text("", "name"), text("", "place")
        over = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, valign=Gtk.Align.END, margin_start=22, margin_bottom=18, css_classes=["over"])
        over.append(self.name)
        over.append(self.place)
        hero = Gtk.Overlay(child=self.scene)
        hero.add_overlay(over)
        self.figures, stats = [], Gtk.Box(spacing=12, homogeneous=True)
        for title in ("Distance", "Climb", "Time"):
            figure = text("", "figure")
            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1, css_classes=["card", "stat"])
            card.append(figure)
            card.append(text(title, "caption", "dim-label"))
            self.figures.append(figure)
            stats.append(card)
        self.climb = Drawing(lambda c, w, h: draw_climb(c, w, h, self.trail, self.progress), "", hexpand=True, vexpand=True)
        climb = Gtk.Box(css_classes=["card", "climb"], overflow=Gtk.Overflow.HIDDEN)
        climb.append(self.climb)
        self.face = Adw.ButtonContent()
        self.button = Gtk.Button(child=self.face, css_classes=["suggested-action", "pill"], halign=Gtk.Align.CENTER, width_request=260)
        self.button.connect("clicked", lambda _: self.start(not self.hiking))
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12, margin_start=18, margin_end=18, margin_top=4, margin_bottom=18)
        for part in (hero, stats, climb, self.button):
            page.append(part)
        view = Adw.ToolbarView(content=page)
        view.add_top_bar(Adw.HeaderBar())
        return view

    def show(self, trail):
        """Shows a trail that no hike has started on."""
        self.trail = trail
        self.name.set_label(trail.name)
        self.place.set_label(trail.place)
        for figure, value in zip(self.figures, (f"{trail.km:.1f} km", f"{trail.climb} m", trail.hours)):
            figure.set_label(value)
        colour = f"#{trail.hills[2]:06x}"
        self.accent.load_from_string(f":root {{ --accent-bg-color: {colour}; --accent-color: {colour}; }}")
        self.scene.name(f"Scene of {trail.name}")
        self.climb.name(f"Climb of {trail.name}")
        self.scene.redraw()
        self.start(False)

    def start(self, hiking):
        """Starts the hike, or ends it."""
        self.hiking, self.progress = hiking, 0.0
        words = "On the trail" if hiking else "Start hike"
        self.face.set_label(words)
        self.face.set_icon_name("mark-location-symbolic" if hiking else "media-playback-start-symbolic")
        self.button.update_property([Gtk.AccessibleProperty.LABEL], [words])
        self.climb.redraw()
        if self.tick:
            GLib.source_remove(self.tick)
        self.tick, self.step = (GLib.timeout_add(28, self.advance) if hiking else 0), 0

    def advance(self):
        """Takes the hike a step further along the climb."""
        self.step += 1
        self.progress = 0.42 * (1 - (1 - self.step / 70) ** 3)
        self.climb.redraw()
        if self.step < 70:
            return GLib.SOURCE_CONTINUE
        self.tick = 0
        return GLib.SOURCE_REMOVE


def activate(app):
    """Opens the window, or brings it forward."""
    if window := app.get_active_window():
        window.present()
        return
    style = Gtk.CssProvider()
    style.load_from_string(CSS)
    Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), style, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    Window(app).present()


if __name__ == "__main__":
    GLib.set_prgname("ridge")
    GLib.set_application_name("Ridge")
    ridge = Adw.Application(application_id="io.github.therogue76.ridge")
    ridge.connect("activate", activate)
    ridge.run()
