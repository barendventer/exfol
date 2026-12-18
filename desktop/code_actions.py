"""Review-only adapters for evaluator-authored source replacements."""
from gi.repository import Adw, Gtk


class SelectionEdit:
    """Capture GTK character offsets and immutable invocation identity.

    A source revision change invalidates even an edit subsequently undone. Marks
    retain the captured range while edits are pending; they never authorize edits
    against a newer document. Code actions pin their target: moving focus to a
    selectable preview can clear GTK's primary source selection without editing
    the source. Selection-expansion requests still track cursor movement.
    """
    def __init__(self, window, track_selection=True):
        self.window = window
        self.track_selection = track_selection
        buffer = window.source.get_buffer()
        self.source = window.text()
        self.revision = window.source_revision
        self.selection_revision = window.selection_revision
        self.insert = buffer.get_iter_at_mark(buffer.get_insert()).get_offset()
        self.bound = buffer.get_iter_at_mark(buffer.get_selection_bound()).get_offset()
        self.start = None
        self.end = None
        self.closed = False

    def current(self):
        window = self.window
        buffer = window.source.get_buffer()
        return (not self.closed and window.source.get_editable()
                and window.source_revision == self.revision and window.text() == self.source
                and (not self.track_selection or (
                    window.selection_revision == self.selection_revision
                    and buffer.get_iter_at_mark(buffer.get_insert()).get_offset() == self.insert
                    and buffer.get_iter_at_mark(buffer.get_selection_bound()).get_offset() == self.bound)))

    def apply(self, replacement, start=None, end=None):
        if not self.current():
            return False
        if start is None and end is None:
            start, end = sorted((self.insert, self.bound))
        if (type(start) is not int or type(end) is not int
                or not 0 <= start < end <= len(self.source)):
            return False
        buffer = self.window.source.get_buffer()
        # Backend targets may differ from the query (a binding name targets its
        # entire RHS). Allocate marks only against the verified source snapshot.
        self.start = buffer.create_mark(None, buffer.get_iter_at_offset(start), True)
        self.end = buffer.create_mark(None, buffer.get_iter_at_offset(end), False)
        buffer.begin_user_action()
        try:
            buffer.delete(buffer.get_iter_at_mark(self.start), buffer.get_iter_at_mark(self.end))
            buffer.insert(buffer.get_iter_at_offset(start), replacement)
            buffer.select_range(buffer.get_iter_at_offset(start + len(replacement)),
                                buffer.get_iter_at_offset(start))
        finally:
            buffer.end_user_action()
        return True

    def close(self):
        if not self.closed:
            buffer = self.window.source.get_buffer()
            if self.start is not None:
                buffer.delete_mark(self.start)
                buffer.delete_mark(self.end)
            self.closed = True


def show_actions(window, snapshot, response):
    """Show backend outcomes; only supplied replacements authorize an edit."""
    if (response.get('protocol') != 'exfol.code-actions' or response.get('version') != 1
            or response.get('status') not in ('available', 'unchanged', 'stopped', 'unavailable', 'error')):
        snapshot.close()
        raise ValueError('Could not read code actions response. See Raw JSON / I/O console.')
    categories = {
        'equivalent-replacement': 'Equivalent replacement',
        'refinement': 'Refinement · narrows solutions',
        'evaluation': 'Evaluation attempt',
    }
    actions = response.get('actions')
    if not isinstance(actions, list) or any(
            not isinstance(action, dict) or not all(isinstance(action.get(key), str)
                for key in ('id', 'category', 'title', 'status'))
            or (action.get('replacement') is not None
                and not isinstance(action['replacement'], str))
            or action.get('category') not in categories
            or type(action.get('targetStart')) is not int
            or type(action.get('targetEnd')) is not int
            or not 0 <= action['targetStart'] < action['targetEnd'] <= len(snapshot.source)
            for action in actions):
        snapshot.close()
        raise ValueError('Could not read code actions response. See Raw JSON / I/O console.')
    if response['status'] in ('unavailable', 'error') and any(
            action.get('replacement') is not None for action in actions):
        snapshot.close()
        raise ValueError('Unavailable code actions response contains replacements.')
    dialog = Adw.Dialog(title='Code actions', content_width=540, content_height=420)
    window.code_actions_dialog = dialog
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12,
                  margin_start=18, margin_end=18, margin_top=18, margin_bottom=18)
    dialog.set_child(box)
    notice = Gtk.Label(xalign=0, wrap=True, selectable=True)
    box.append(notice)
    listing = Gtk.ListBox(selection_mode=Gtk.SelectionMode.SINGLE)
    box.append(Gtk.ScrolledWindow(vexpand=True, child=listing))
    for action in actions:
        row = Gtk.ListBoxRow()
        content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6,
                          margin_start=8, margin_end=8, margin_top=8, margin_bottom=8)
        content.append(Gtk.Label(label=action['title'], xalign=0, wrap=True))
        category = Gtk.Label(label=categories[action['category']], xalign=0, wrap=True)
        category.add_css_class('dim-label')
        content.append(category)
        content.append(Gtk.Label(label='Original expression', xalign=0))
        original = Gtk.Label(label=snapshot.source[action['targetStart']:action['targetEnd']],
                             xalign=0, wrap=True, selectable=False)
        original.set_can_target(False)
        original.add_css_class('monospace')
        content.append(original)
        if action.get('replacement') is not None:
            content.append(Gtk.Label(label='Replacement', xalign=0))
            preview = Gtk.Label(label=action['replacement'], xalign=0, wrap=True, selectable=False)
            preview.set_can_target(False)
            preview.add_css_class('monospace')
            content.append(preview)
        explanation = action.get('summary') or action.get('reason')
        if explanation:
            content.append(Gtk.Label(label=explanation, xalign=0, wrap=True))
        row.set_child(content)
        row.code_action = action
        listing.append(row)
    buttons = Gtk.Box(spacing=8, halign=Gtk.Align.END)
    cancel = Gtk.Button(label='Cancel')
    apply = Gtk.Button(label='Apply replacement', sensitive=False)
    buttons.append(cancel)
    buttons.append(apply)
    box.append(buttons)
    def refresh(*_):
        current = snapshot.current()
        notice.set_text('Source changed. Request code actions again.' if not current else
                        response.get('summary') or response.get('reason')
                        or 'Review a replacement, then apply it.')
        row = listing.get_selected_row()
        apply.set_sensitive(current and row is not None
                            and row.code_action.get('replacement') is not None)
    def accept(_):
        row = listing.get_selected_row()
        if (row is not None and row.code_action.get('replacement') is not None
                and snapshot.apply(row.code_action['replacement'],
                    row.code_action['targetStart'], row.code_action['targetEnd'])):
            window.status.set_text('Replacement applied · Undo to restore selection.')
            dialog.close()
        else:
            refresh()
    cancel.connect('clicked', lambda _: dialog.close())
    apply.connect('clicked', accept)
    listing.connect('row-selected', refresh)
    buffer = window.source.get_buffer()
    handlers = [buffer.connect('changed', refresh), buffer.connect('mark-set', refresh)]
    def closed(*_):
        for handler in handlers:
            buffer.disconnect(handler)
        snapshot.close()
    dialog.connect('closed', closed)
    refresh()
    window.code_actions_notice = notice
    window.code_actions_apply = apply
    window.code_actions_list = listing
    dialog.present(window)
