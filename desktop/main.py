#!/usr/bin/env python3
"""A small native editor around the real Exfol Next command-line driver."""
import json
import os
from pathlib import Path
import tempfile
import sys

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("GtkSource", "5")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk, GtkSource, Pango

from results import clear, render
from code_actions import SelectionEdit, show_actions


def positive_limit(name, default):
    """Invocation limits are host containment, never semantic conclusions."""
    raw = os.environ.get(name, str(default))
    try:
        value = int(raw)
    except ValueError:
        raise ValueError(name + " must be a positive integer") from None
    if not 1 <= value <= 2147483647:
        raise ValueError(name + " must be between 1 and 2147483647")
    return value


WALL_SECONDS = positive_limit("EXFOL_DESKTOP_TIMEOUT", 120)
OUTPUT_BYTES = positive_limit("EXFOL_DESKTOP_OUTPUT_BYTES", 2097152)
HEAP_MIB = positive_limit("EXFOL_DESKTOP_HEAP_MIB", 8192)


class Editor(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Exfol", default_width=960,
                         default_height=760, width_request=320, height_request=480)
        self.owner_application = app
        self.path = None
        self.process = None
        self.snapshot = None
        self.cancelled = False
        self.input_closed = False
        self.input_busy = False
        self.timer = None
        self.stop_reason = None
        self.output_bytes = 0
        self.console_resize_source = None
        self.closing = False
        self.effects = False
        self.probe_summary = None
        self.last_probe_report = None
        self.result_inputs = None
        self.spinner_timer = None
        self.probe_protocol_error = None
        self.code_action_snapshot = None
        self.source_revision = 0
        self.selection_revision = 0
        self.response_mode = "probe"
        self.connect("close-request", self.close_requested)
        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.set_content(body)
        header = Adw.HeaderBar()
        body.append(header)
        self.open_button = Gtk.Button(icon_name="document-open-symbolic", tooltip_text="Open file · Ctrl+O")
        self.open_button.connect("clicked", lambda _: self.confirm_discard(self.open_file))
        header.pack_start(self.open_button)
        save = Gtk.Button(icon_name="document-save-symbolic", tooltip_text="Save file · Ctrl+S")
        save.connect("clicked", lambda _: self.save_file())
        header.pack_start(save)
        self.title_label = Adw.WindowTitle(title="Exfol", subtitle="Untitled")
        header.set_title_widget(self.title_label)
        commands = Gtk.Button(icon_name="system-search-symbolic")
        commands.set_tooltip_text("Search actions · Ctrl+Shift+P")
        commands.connect("clicked", lambda _: self.show_commands())
        header.pack_end(commands)
        manager = GtkSource.LanguageManager()
        manager.set_search_path([str(Path(__file__).parent / "language-specs")] + manager.get_search_path())
        buffer = GtkSource.Buffer()
        buffer.set_language(manager.get_language("exfol"))
        self.source = GtkSource.View(buffer=buffer, monospace=True, show_line_numbers=True,
                                     auto_indent=True, indent_on_tab=True, indent_width=2, insert_spaces_instead_of_tabs=True,
                                     top_margin=12, bottom_margin=12, left_margin=12, right_margin=12)
        self.word_completion = GtkSource.CompletionWords.new("Document words")
        self.word_completion.register(buffer)
        self.source.get_completion().add_provider(self.word_completion)
        style = Adw.StyleManager.get_default()
        def update_scheme(*_):
            scheme = GtkSource.StyleSchemeManager.get_default().get_scheme(
                "Adwaita-dark" if style.get_dark() else "Adwaita")
            buffer.set_style_scheme(scheme)
        style.connect("notify::dark", update_scheme)
        update_scheme()
        self.source.get_buffer().connect("modified-changed", self.update_title)
        source_scroll = Gtk.ScrolledWindow(vexpand=True, child=self.source)
        source_panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        source_panel.append(Gtk.Label(label="Source", xalign=0, margin_start=12))
        source_panel.append(source_scroll)
        self.panes = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL, vexpand=True,
                               start_child=source_panel, resize_start_child=True,
                               resize_end_child=True, shrink_start_child=True, shrink_end_child=True)
        self.panes.set_position(540)
        body.append(self.panes)
        breakpoint = Adw.Breakpoint.new(Adw.BreakpointCondition.parse("max-width: 760px"))
        breakpoint.add_setter(self.panes, "orientation", Gtk.Orientation.VERTICAL)
        breakpoint.connect("apply", lambda _: self.panes.set_position(260))
        breakpoint.connect("unapply", lambda _: self.panes.set_position(540))
        self.add_breakpoint(breakpoint)
        # Wrap inputs independently, but move the action group as one unit.
        self.controls = Adw.WrapBox(child_spacing=8, line_spacing=6,
                                    margin_start=12, margin_end=12)
        self.query = Gtk.Entry(placeholder_text="Expression to probe", hexpand=True)
        self.query.set_tooltip_text("Probe expression · Enter")
        self.query.connect("activate", lambda _: self.start(False))
        self.controls.append(self.query)
        self.limit = Gtk.SpinButton.new_with_range(0, 2000000000, 100)
        self.limit.set_value(10000)
        self.limit.set_tooltip_text("Reduction steps allowed (0–2,000,000,000)")
        self.controls.append(self.limit)
        self.probe_button = Gtk.Button(icon_name="edit-find-symbolic", tooltip_text="Probe expression · Enter in expression field")
        self.probe_button.add_css_class("suggested-action")
        self.probe_button.connect("clicked", lambda _: self.start(False))
        self.run_button = Gtk.Button(icon_name="media-playback-start-symbolic", tooltip_text="Run program I/O")
        self.run_button.connect("clicked", lambda _: self.start(True))
        self.cancel_button = Gtk.Button(icon_name="process-stop-symbolic", tooltip_text="Cancel execution", sensitive=False)
        self.cancel_button.connect("clicked", self.cancel)
        self.probe_actions = Gtk.Box(spacing=6, halign=Gtk.Align.START, valign=Gtk.Align.CENTER)
        for button in (self.probe_button, self.run_button, self.cancel_button):
            button.set_size_request(36, 36)
            button.set_halign(Gtk.Align.CENTER)
            button.set_valign(Gtk.Align.CENTER)
            self.probe_actions.append(button)
        self.controls.append(self.probe_actions)
        self.status = Gtk.Label(label="Ready",
                                wrap=True, lines=2, ellipsize=Pango.EllipsizeMode.END,
                                xalign=0, margin_start=12, margin_end=12)
        self.status.connect("notify::label", lambda label, _: label.set_tooltip_text(label.get_text()))
        self.output = Gtk.TextView(editable=False, monospace=True, wrap_mode=Gtk.WrapMode.WORD_CHAR,
                                   left_margin=12, right_margin=12)
        result_panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8,
                               margin_start=12, margin_end=12, margin_bottom=12)
        self.result_panel = result_panel
        result_panel.append(self.controls)
        status_row = Gtk.Box(spacing=6)
        self.spinner = Gtk.Spinner(visible=False)
        status_row.append(self.spinner)
        status_row.append(self.status)
        result_panel.append(status_row)
        self.stale_notice = Gtk.Label(xalign=0, wrap=True, visible=False)
        self.stale_notice.add_css_class("warning")
        result_panel.append(self.stale_notice)
        result_panel.append(Gtk.Label(label="Results", xalign=0))
        self.result_expansion = {}
        self.results = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        result_panel.append(self.results)
        self.raw = Gtk.Expander(label="Raw JSON / I/O console", expanded=True)
        # TextView needs a scroller for its incremental text layout. Bound the
        # console's natural height so streaming output remains virtualized.
        self.output_scroll = Gtk.ScrolledWindow(child=self.output, hexpand=True,
            hscrollbar_policy=Gtk.PolicyType.NEVER, vscrollbar_policy=Gtk.PolicyType.AUTOMATIC,
            propagate_natural_height=True, min_content_height=28, max_content_height=320)
        self.raw.set_child(self.output_scroll)
        self.output.get_buffer().connect('changed', self.queue_console_resize)
        self.output.connect('map', self.queue_console_resize)
        self.output_scroll.get_vadjustment().connect('changed', self.queue_console_resize)
        result_panel.append(self.raw)
        self.panes.set_end_child(Gtk.ScrolledWindow(vexpand=True, child=result_panel))
        self.input_expander = Gtk.Expander(label="Program input", expanded=True,
                                           margin_bottom=8)
        input_panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.input_expander.set_child(input_panel)
        result_panel.append(self.input_expander)
        self.input_status = Gtk.Label(label="Run a program to send input.", xalign=0,
                                      wrap=True, margin_start=12, margin_end=12)
        input_panel.append(self.input_status)
        stdin_bar = Adw.WrapBox(child_spacing=8, line_spacing=6,
                                margin_start=12, margin_end=12, margin_bottom=12)
        self.stdin = Gtk.Entry(placeholder_text="Standard input (one line)", hexpand=True,
                               max_length=4096, sensitive=False)
        self.stdin.connect("activate", self.send_input)
        stdin_bar.append(self.stdin)
        self.send_button = Gtk.Button(icon_name="mail-send-symbolic", tooltip_text="Send input line · Enter", sensitive=False)
        self.send_button.connect("clicked", self.send_input)
        input_actions = Gtk.Box(spacing=6, halign=Gtk.Align.START, valign=Gtk.Align.CENTER)
        input_actions.append(self.send_button)
        self.eof_button = Gtk.Button(label="EOF", tooltip_text="Close program input", sensitive=False)
        self.eof_button.connect("clicked", self.send_eof)
        input_actions.append(self.eof_button)
        stdin_bar.append(input_actions)
        input_panel.append(stdin_bar)
        self.install_actions()
        selection_menu = Gio.Menu()
        selection_menu.append("Expand selection to expression", "win.expand-expression")
        selection_menu.append("Code actions…", "win.code-actions")
        selection_menu.append("Probe selection (Ctrl+Enter)", "win.probe-selection")
        selection_menu.append("Toggle line comments (Ctrl+/)", "win.toggle-comments")
        self.source.set_extra_menu(selection_menu)
        buffer.connect("notify::has-selection", lambda *_: self.update_selection_action())
        buffer.connect("mark-set", self.selection_changed)
        self.update_selection_action()
        self.connect("notify::focus-widget", lambda *_: self.update_comment_action())
        self.update_comment_action()
        for widget, name in ((self.source, "Source"), (self.query, "Expression to probe"),
                             (self.limit, "Reduction step limit"), (self.stdin, "Program input"),
                             (self.output, "Raw JSON and program output")):
            widget.update_property([Gtk.AccessibleProperty.LABEL], [name])
        for widget in (self.open_button, save, commands, self.probe_button, self.run_button,
                       self.cancel_button, self.send_button, self.eof_button):
            widget.update_property([Gtk.AccessibleProperty.LABEL],
                                   [widget.get_tooltip_text().split(" · ")[0]])
        buffer.connect("changed", self.source_changed)
        buffer.connect("changed", self.update_result_freshness)
        self.query.connect("changed", self.update_result_freshness)
        self.limit.connect("value-changed", self.update_result_freshness)
        self.restore_last_file()

    def update_result_freshness(self, *_):
        """Compare retained display inputs without executing or changing the program."""
        changed = []
        if self.result_inputs is not None:
            source, query, limit = self.result_inputs
            if source != self.text():
                changed.append("source")
            if query is not None and query != self.query.get_text():
                changed.append("expression")
            if limit is not None and limit != self.limit.get_value_as_int():
                changed.append("step limit")
        self.stale_notice.set_text("Earlier snapshot · " + ", ".join(changed) + " changed."
                                   if changed else "")
        self.stale_notice.set_visible(bool(changed))

    def install_actions(self):
        actions = {
            "open": lambda: self.confirm_discard(self.open_file), "save": self.save_file,
            "probe": self.probe_context, "probe-selection": self.probe_selection,
            "toggle-comments": self.toggle_comments, "code-actions": self.code_actions,
            "expand-expression": self.expand_expression,
            "comment-source": lambda: self.toggle_comments() if self.source_focused() else None,
            "run-io": lambda: self.start(True),
            "cancel": self.cancel, "commands": self.show_commands,
        }
        for name, callback in actions.items():
            action = Gio.SimpleAction.new(name, None)
            action.connect("activate", lambda _, parameter, call=callback: call())
            self.add_action(action)
        for name, shortcuts in {"open": ["<Control>o"], "save": ["<Control>s"],
                                "probe": ["<Control>Return"],
                                "comment-source": ["<Control>slash"],
                                "commands": ["<Control><Shift>p"]}.items():
            self.owner_application.set_accels_for_action("win." + name, shortcuts)

    def show_commands(self):
        dialog = Adw.Dialog(title="Commands", content_width=460, content_height=420)
        self.command_dialog = dialog
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12,
                      margin_start=18, margin_end=18, margin_top=18, margin_bottom=18)
        dialog.set_child(box)
        search = Gtk.SearchEntry(placeholder_text="Search commands")
        box.append(search)
        listing = Gtk.ListBox(selection_mode=Gtk.SelectionMode.SINGLE)
        self.command_list = listing
        self.command_search = search
        box.append(Gtk.ScrolledWindow(vexpand=True, child=listing,
                                       hscrollbar_policy=Gtk.PolicyType.NEVER))
        commands = [
            ("Probe expression…", "Enter an expression to inspect", "configure-probe"),
            ("Probe selection", "Inspect selected source text · Ctrl+Enter", "probe-selection"),
            ("Code actions…", "Review replacements for an expression or binding", "code-actions"),
            ("Expand selection to expression", "Select the enclosing expression", "expand-expression"),
            ("Toggle line comments", "Comment or uncomment source lines · Ctrl+/", "toggle-comments"),
            ("Run I/O", "Run the current program", "run-io"),
            ("Open file…", "Choose an Exfol source file · Ctrl+O", "open"),
            ("Save file", "Save source · Ctrl+S", "save"),
            ("Cancel execution", "Stop the current run", "cancel"),
        ]
        for title, hint, action in commands:
            row = Gtk.ListBoxRow()
            content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4,
                              margin_start=8, margin_end=8, margin_top=8, margin_bottom=8)
            content.append(Gtk.Label(label=title, xalign=0))
            content.append(Gtk.Label(label=hint, xalign=0, wrap=True))
            row.set_child(content)
            row.command_text = (title + " " + hint).lower()
            row.command_action = action
            listing.append(row)
        listing.set_filter_func(lambda row: search.get_text().lower() in row.command_text)
        search.connect("search-changed", lambda _: listing.invalidate_filter())
        def activate(_, row):
            dialog.close()
            if row.command_action == "configure-probe":
                self.query.grab_focus()
                self.status.set_text("Enter an expression, then press Enter.")
            else:
                if row.command_action == "toggle-comments":
                    self.source.grab_focus()
                    self.update_comment_action()
                self.activate_action("win." + row.command_action, None)
        listing.connect("row-activated", activate)
        def activate_search(_):
            row = listing.get_selected_row()
            if row is None or not row.get_child_visible():
                row = listing.get_first_child()
                while row is not None and not row.get_child_visible():
                    row = row.get_next_sibling()
            if row is not None:
                activate(listing, row)
        search.connect("activate", activate_search)
        def navigate_search(_, keyval, keycode, state):
            if keyval != Gdk.KEY_Down:
                return False
            row = listing.get_first_child()
            while row is not None and not row.get_child_visible():
                row = row.get_next_sibling()
            if row is not None:
                listing.select_row(row)
                row.grab_focus()
            return True
        keyboard = Gtk.EventControllerKey()
        keyboard.connect("key-pressed", navigate_search)
        search.add_controller(keyboard)
        dialog.present(self)
        search.grab_focus()

    def update_title(self, *_):
        name = str(self.path) if self.path else "Untitled"
        if self.source.get_buffer().get_modified():
            name += " •"
        self.title_label.set_subtitle(name)

    def text(self):
        buffer = self.source.get_buffer()
        return buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), True)

    def append_output(self, text):
        buffer = self.output.get_buffer()
        buffer.insert(buffer.get_end_iter(), text)

    def queue_console_resize(self, *_):
        if self.console_resize_source is None:
            self.console_resize_source = GLib.idle_add(self.resize_console)

    def resize_console(self):
        self.console_resize_source = None
        if self.output.get_width() > 0:
            # Derive the actual wrapped extent, not adjustment.upper: the latter
            # is at least the old viewport height and would prevent shrinking.
            end = self.output.get_buffer().get_end_iter()
            rectangle = self.output.get_iter_location(end)
            height = rectangle.y + rectangle.height + self.output.get_top_margin() + self.output.get_bottom_margin()
            self.output_scroll.set_min_content_height(max(28, min(320, height)))
        return GLib.SOURCE_REMOVE

    def error(self, message):
        self.status.set_text(message)

    def confirm_discard(self, action, closing=False):
        if not self.source.get_buffer().get_modified():
            action()
            return
        dialog = Adw.MessageDialog(transient_for=self, heading="Save changes before closing?" if closing else "Discard unsaved changes?",
                                   body="Save the file first to keep your edits.")
        dialog.add_response("cancel", "Cancel")
        dialog.add_response("discard", "Discard")
        if closing:
            dialog.add_response("save", "Save and Exit")
            dialog.set_response_appearance("save", Adw.ResponseAppearance.SUGGESTED)
        dialog.set_response_appearance("discard", Adw.ResponseAppearance.DESTRUCTIVE)
        dialog.set_default_response("cancel")
        dialog.set_close_response("cancel")
        self.unsaved_dialog = dialog
        def respond(_, response):
            self.unsaved_dialog = None
            if response == "discard":
                action()
            elif response == "save":
                self.save_file(after_save=action)
        dialog.connect("response", respond)
        dialog.present()

    def close_requested(self, *_):
        self.confirm_discard(self.finish_close, closing=True)
        return True

    def finish_close(self):
        if self.closing:
            return
        self.closing = True
        if self.process:
            # Retain the main loop until the asynchronous wait reaps the engine.
            self.owner_application.hold()
        self.cancel()
        self.cleanup_snapshot()
        self.destroy()

    def choose_file(self, save, callback):
        chooser = Gtk.FileChooserNative(title="Save Exfol File" if save else "Open Exfol File",
            transient_for=self, action=Gtk.FileChooserAction.SAVE if save else Gtk.FileChooserAction.OPEN,
            accept_label="Save" if save else "Open", cancel_label="Cancel")
        self.file_chooser = chooser
        if save:
            chooser.set_current_name("untitled.exfol")

        def response(dialog, result):
            if result == Gtk.ResponseType.ACCEPT:
                path = dialog.get_file().get_path()
                if path:
                    callback(Path(path))
                else:
                    self.error("Only local files are supported.")
            dialog.destroy()
            self.file_chooser = None

        chooser.connect("response", response)
        chooser.show()

    def state_file(self):
        """Only the last successful file path is persisted, never unsaved text."""
        return Path(GLib.get_user_state_dir()) / "exfol" / "editor.json"

    def remember_file(self):
        try:
            state = self.state_file()
            state.parent.mkdir(parents=True, exist_ok=True)
            Gio.File.new_for_path(str(state)).replace_contents(
                json.dumps({"last_file": str(self.path.absolute())}).encode("utf-8"),
                None, False, Gio.FileCreateFlags.PRIVATE, None)
        except (OSError, GLib.Error) as problem:
            self.error("File ready; could not remember it: " + str(problem))

    def restore_last_file(self):
        # Restoration is startup assistance, never a replacement for current edits.
        if self.path is not None or self.source.get_buffer().get_modified():
            return
        try:
            state = json.loads(self.state_file().read_text(encoding="utf-8"))
            path = state.get("last_file") if isinstance(state, dict) else None
            if not isinstance(path, str) or not Path(path).is_absolute() or "\0" in path:
                raise ValueError("invalid last file path")
        except FileNotFoundError:
            return
        except (OSError, UnicodeError, ValueError) as problem:
            self.error("Could not restore last file: " + str(problem))
            return
        self.load_file(Path(path))

    def load_file(self, path):
        try:
            source = path.read_text(encoding="utf-8")
        except (OSError, UnicodeError) as problem:
            self.error(str(problem))
            return False
        self.path = path
        self.source.get_buffer().set_text(source)
        self.source.get_buffer().set_modified(False)
        self.update_title()
        self.remember_file()
        return True

    def open_file(self):
        self.choose_file(False, self.load_file)

    def save_file(self, after_save=None):
        def save(path):
            try:
                Gio.File.new_for_path(str(path)).replace_contents(
                    self.text().encode("utf-8"), None, False, Gio.FileCreateFlags.NONE, None)
            except (OSError, UnicodeError, GLib.Error) as problem:
                self.error(str(problem))
                return
            self.path = path
            self.source.get_buffer().set_modified(False)
            self.update_title()
            self.remember_file()
            if after_save is not None:
                after_save()
        if self.path:
            save(self.path)
        else:
            self.choose_file(True, save)

    def set_busy(self, busy, effects=False):
        self.effects = effects if busy else False
        if self.spinner_timer:
            GLib.source_remove(self.spinner_timer)
            self.spinner_timer = None
        if busy:
            def show_progress():
                self.spinner_timer = None
                self.spinner.set_visible(True)
                self.spinner.start()
                return GLib.SOURCE_REMOVE
            self.spinner_timer = GLib.timeout_add_seconds(3, show_progress)
        else:
            self.spinner.stop()
            self.spinner.set_visible(False)
        self.query.set_sensitive(not busy)
        self.limit.set_sensitive(not busy)
        self.probe_button.set_sensitive(not busy)
        self.run_button.set_sensitive(not busy)
        self.cancel_button.set_sensitive(busy)
        self.update_selection_action()
        for widget in (self.stdin, self.send_button, self.eof_button):
            widget.set_sensitive(busy and effects and not self.input_closed and not self.input_busy)
        self.input_status.set_text("Input is open." if busy and effects else
                                   "Input is unavailable during a probe." if busy else
                                   "Run a program to send input.")

    def selected_expression(self):
        """Return literal selected source; never infer enclosing lexical scope."""
        buffer = self.source.get_buffer()
        bounds = buffer.get_selection_bounds()
        return buffer.get_text(*bounds, True) if bounds else None

    def update_selection_action(self):
        action = self.lookup_action("probe-selection")
        action.set_enabled(self.process is None and bool(self.selected_expression()))
        self.lookup_action("expand-expression").set_enabled(self.process is None)
        self.lookup_action("code-actions").set_enabled(
            self.process is None)

    def source_focused(self):
        focus = self.get_focus()
        return focus is self.source or (focus is not None and focus.is_ancestor(self.source))

    def update_comment_action(self):
        self.lookup_action("comment-source").set_enabled(
            self.source_focused() and self.source.get_editable())
        self.lookup_action("toggle-comments").set_enabled(self.source.get_editable())

    def toggle_comments(self):
        """Toggle whole nonblank lines, retaining insertion/selection endpoints.

        Mixed lines gain # followed by a space, including commented lines.
        Uncommenting removes # and one optional space; a mixed toggle pair
        restores the original text. Existing bare # comments gain a space
        when commented again.
        Offsets are GTK character offsets, including for non-ASCII source.
        """
        if not self.source.get_editable():
            return
        buffer = self.source.get_buffer()
        insert = buffer.get_iter_at_mark(buffer.get_insert()).get_offset()
        bound = buffer.get_iter_at_mark(buffer.get_selection_bound()).get_offset()
        start, end = sorted((insert, bound))
        first = buffer.get_iter_at_offset(start).get_line()
        end_iter = buffer.get_iter_at_offset(end)
        last = end_iter.get_line()
        if start != end and end_iter.starts_line():
            last -= 1
        lines = self.text().split("\n")
        edits = []
        offset = 0
        for number, line in enumerate(lines):
            if first <= number <= last and line.strip():
                indentation = len(line) - len(line.lstrip(" \t"))
                tail = line[indentation:]
                edits.append((offset + indentation, tail.startswith("#"),
                              2 if tail.startswith("# ") else 1))
            offset += len(line) + 1
        if not edits:
            return
        uncomment = all(commented for _, commented, _ in edits)
        def mapped(endpoint):
            if uncomment:
                return endpoint - sum(min(width, max(0, endpoint - position))
                                      for position, _, width in edits)
            return endpoint + sum(2 for position, _, _ in edits if position <= endpoint)
        buffer.begin_user_action()
        try:
            for position, _, width in reversed(edits):
                at = buffer.get_iter_at_offset(position)
                if uncomment:
                    after = at.copy()
                    after.forward_chars(width)
                    buffer.delete(at, after)
                else:
                    buffer.insert(at, "# ")
            buffer.select_range(buffer.get_iter_at_offset(mapped(insert)),
                                buffer.get_iter_at_offset(mapped(bound)))
        finally:
            buffer.end_user_action()

    def selection_changed(self, buffer, location, mark):
        if mark in (buffer.get_insert(), buffer.get_selection_bound()):
            self.selection_revision += 1

    def source_changed(self, *_):
        self.source_revision += 1

    def expand_expression(self):
        if self.process:
            return
        self.code_action_snapshot = SelectionEdit(self)
        self.start(False, "", mode="expression-range")

    def code_actions(self):
        if self.process:
            return
        expression = self.selected_expression() or ""
        self.code_action_snapshot = SelectionEdit(self, track_selection=False)
        self.start(False, expression, mode="code-actions")

    def probe_selection(self):
        expression = self.selected_expression()
        if expression is None or not expression.strip():
            self.error("Select an expression to probe.")
            return
        self.start(False, expression)

    def probe_context(self):
        # An explicitly focused query field wins over a lingering source selection.
        focus = self.get_focus()
        query_focused = focus is self.query or (focus is not None and focus.is_ancestor(self.query))
        if not query_focused and self.selected_expression() is not None:
            self.probe_selection()
        else:
            self.start(False)

    def start(self, effects, expression=None, mode="probe"):
        if self.process:
            return
        query = self.query.get_text() if expression is None else expression
        if not effects and mode == "probe" and not query.strip():
            self.error("Enter an expression to probe.")
            return
        self.response_mode = mode
        directory = self.path.parent if self.path else Path.cwd()
        try:
            with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", suffix=".exfol",
                                             prefix=".exfol-editor-", dir=directory, delete=False) as file:
                self.snapshot = Path(file.name)
                file.write(self.text())
            executable = os.environ.get("EXFOL_NEXT_EXECUTABLE", "exfol-next")
            arguments = ([executable, "run", "--standard-io", str(self.snapshot)] if effects else
                         [executable, mode, "--limit", str(self.limit.get_value_as_int()),
                          str(self.snapshot), query])
            if mode == "code-actions":
                first, last = sorted((self.code_action_snapshot.insert, self.code_action_snapshot.bound))
                arguments[2:2] = ["--selection-start", str(first), "--selection-end", str(last)]
            if mode == "expression-range":
                first, last = sorted((self.code_action_snapshot.insert, self.code_action_snapshot.bound))
                arguments = [executable, mode, str(self.snapshot), str(first), str(last)]
            arguments += ["+RTS", f"-M{HEAP_MIB}m", "-RTS"]
            launcher = Gio.SubprocessLauncher.new(Gio.SubprocessFlags.STDIN_PIPE |
                Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_MERGE)
            launcher.set_cwd(str(directory))
            self.process = launcher.spawnv(arguments)
        except (OSError, GLib.Error) as problem:
            self.cleanup_snapshot()
            if mode != "probe" and self.code_action_snapshot is not None:
                self.code_action_snapshot.close()
            self.error(str(problem))
            return
        self.cancelled = False
        self.stop_reason = None
        self.output_bytes = 0
        self.input_closed = False
        self.input_busy = False
        self.last_probe_expression = None if effects else query
        self.result_inputs = (self.text(), self.query.get_text() if not effects and expression is None else None,
                              self.limit.get_value_as_int() if not effects else None)
        self.probe_protocol_error = None
        self.update_result_freshness()
        self.set_busy(True, effects)
        self.output.get_buffer().set_text("")
        clear(self.results)
        self.probe_summary = None
        self.last_probe_report = None
        self.status.set_text("Running program…" if effects else
                             "Finding code actions…" if mode == "code-actions" else
                             "Finding enclosing expression…" if mode == "expression-range" else "Probing…")
        self.read_output(self.process, effects, [])
        self.timer = GLib.timeout_add_seconds(WALL_SECONDS, self.timed_out)
        if not effects:
            self.process.get_stdin_pipe().close(None)

    def read_output(self, process, effects, chunks):
        def received(stream, result):
            try:
                data = stream.read_bytes_finish(result).get_data()
            except GLib.Error as problem:
                self.append_output(str(problem) + "\n")
                data = b""
            if data:
                self.output_bytes += len(data)
                if self.output_bytes > OUTPUT_BYTES:
                    self.stop_reason = "Output limit reached"
                    process.force_exit()
                    process.wait_async(None, self.finished)
                    return
                # Keep raw bytes for probe JSON; incremental UTF-8 decoding for I/O.
                if effects:
                    self.append_output(self.decoder.decode(data))
                    # A sentinel keeps the decoder alive across reads.
                    chunks[:] = [b"started"]
                else:
                    chunks.append(data)
                self.read_output(process, effects, chunks)
            else:
                if effects:
                    self.append_output(self.decoder.decode(b"", final=True))
                else:
                    raw = b"".join(chunks).decode("utf-8", errors="replace")
                    try:
                        response = json.loads(raw)
                        self.append_output(json.dumps(response, indent=2, ensure_ascii=False) + "\n")
                        if not isinstance(response, dict):
                            raise ValueError("Expected a probe response object")
                        if isinstance(response, dict):
                            if self.response_mode in ("code-actions", "expression-range"):
                                self.pending_code_actions = response
                            else:
                                self.last_probe_report = response
                                self.probe_summary = render(self.results, response, self.result_expansion)
                    except ValueError:
                        self.probe_protocol_error = "Could not read probe response. See Raw JSON / I/O console."
                        self.append_output(raw)
                process.wait_async(None, self.finished)
        if effects and not chunks:
            import codecs
            self.decoder = codecs.getincrementaldecoder("utf-8")(errors="replace")
        process.get_stdout_pipe().read_bytes_async(4096, GLib.PRIORITY_DEFAULT, None, received)

    def finished(self, process, result):
        if self.timer:
            GLib.source_remove(self.timer)
            self.timer = None
        try:
            process.wait_finish(result)
            status = ("Cancelled" if self.cancelled else
                      "Finished · exit " + str(process.get_exit_status()) if process.get_if_exited() else
                      "Interrupted")
            if self.probe_summary and process.get_if_exited() and not self.cancelled:
                status = self.probe_summary
                if process.get_exit_status() != 0:
                    status += " · exit " + str(process.get_exit_status())
            self.status.set_text(self.stop_reason or ("Cancelled" if self.cancelled else self.probe_protocol_error or status))
        except GLib.Error as problem:
            self.error(str(problem))
        self.process = None
        if self.response_mode in ("code-actions", "expression-range"):
            response = getattr(self, "pending_code_actions", None)
            self.pending_code_actions = None
            if response is not None and not self.cancelled and not self.stop_reason and not self.probe_protocol_error:
                try:
                    if self.response_mode == "expression-range":
                        self.apply_expression_range(response)
                    else:
                        show_actions(self, self.code_action_snapshot, response)
                except ValueError as problem:
                    self.error(str(problem))
            else:
                self.code_action_snapshot.close()
            self.response_mode = "probe"
        self.cleanup_snapshot()
        self.set_busy(False)
        if self.closing:
            self.owner_application.release()

    def apply_expression_range(self, response):
        snapshot = self.code_action_snapshot
        try:
            if (response.get("protocol") != "exfol.expression-range" or response.get("version") != 1
                    or response.get("status") not in ("available", "unavailable")):
                raise ValueError("Could not read expression selection response.")
            if not snapshot.current():
                self.status.set_text("Source or selection changed. Expand selection again.")
            elif response.get("status") == "unavailable":
                self.status.set_text(response.get("reason") or "No enclosing expression available.")
            else:
                start, end = response.get("start"), response.get("end")
                if (type(start) is not int or type(end) is not int
                        or not 0 <= start < end <= len(snapshot.source)):
                    raise ValueError("Could not read expression selection range.")
                buffer = self.source.get_buffer()
                buffer.select_range(buffer.get_iter_at_offset(end), buffer.get_iter_at_offset(start))
                self.status.set_text("Expression selected")
        finally:
            snapshot.close()

    def timed_out(self):
        self.timer = None
        if self.process:
            self.stop_reason = "Time limit reached"
            self.process.force_exit()
        return GLib.SOURCE_REMOVE

    def cleanup_snapshot(self):
        if self.snapshot:
            try:
                self.snapshot.unlink(missing_ok=True)
            except OSError as problem:
                self.append_output("Could not remove temporary file: " + str(problem) + "\n")
            self.snapshot = None

    def cancel(self, *_):
        if self.process:
            self.cancelled = True
            self.process.force_exit()

    def send_input(self, *_):
        if not self.process or not self.effects or self.input_closed or self.input_busy:
            return
        self.input_busy = True
        self.stdin.set_sensitive(False)
        self.input_status.set_text("Sending program input…")
        self.send_button.set_sensitive(False)
        self.eof_button.set_sensitive(False)
        data = (self.stdin.get_text() + "\n").encode("utf-8")
        self.stdin.set_text("")
        process = self.process

        def sent(stream, result):
            try:
                stream.write_all_finish(result)
            except GLib.Error as problem:
                self.error(str(problem))
            if self.process is not process:
                return
            self.input_busy = False
            enabled = bool(self.process) and not self.input_closed
            self.stdin.set_sensitive(enabled)
            self.input_status.set_text("Input is open." if enabled else "Program input is closed.")
            self.send_button.set_sensitive(enabled)
            self.eof_button.set_sensitive(enabled)
        self.process.get_stdin_pipe().write_all_async(data, GLib.PRIORITY_DEFAULT, None, sent)

    def send_eof(self, *_):
        if self.process and self.effects and not self.input_closed and not self.input_busy:
            self.input_closed = True
            self.input_status.set_text("Program input is closed (EOF sent).")
            self.stdin.set_sensitive(False)
            self.send_button.set_sensitive(False)
            self.eof_button.set_sensitive(False)
            self.process.get_stdin_pipe().close_async(GLib.PRIORITY_DEFAULT, None, self.eof_sent)

    def eof_sent(self, stream, result):
        try:
            stream.close_finish(result)
        except GLib.Error as problem:
            self.error(str(problem))


def main():
    app = Adw.Application(application_id="org.exfol.Editor",
                          flags=Gio.ApplicationFlags.NON_UNIQUE)
    def activate(application):
        window = Editor(application)
        window.present()
        if "--smoke-test" in sys.argv:
            GLib.idle_add(lambda: (window.destroy(), application.quit(), GLib.SOURCE_REMOVE)[-1])
    app.connect("activate", activate)
    return app.run(None)


if __name__ == "__main__":
    raise SystemExit(main())
