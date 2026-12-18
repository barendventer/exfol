"""Desktop boundary checks with the real GTK widgets and native evaluator.

Run through scripts/dev desktop-test. The default runner uses an isolated display; fixtures
are temporary, and native I/O only echoes supplied input without writing files.
"""
import json
import os
from pathlib import Path
import re
import sys
import tempfile

# Set before importing GTK: GLib caches the XDG directory on first access.
temporary = tempfile.TemporaryDirectory(prefix='exfol-desktop-test-')
os.environ['XDG_STATE_HOME'] = str(Path(temporary.name) / 'state')

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'desktop'))
import main as desktop
from results import render
from gi.repository import Adw, Gio, GLib, Gtk, GtkSource


def children(widget):
    child = widget.get_first_child()
    while child:
        yield child
        child = child.get_next_sibling()


def titles(widget):
    return [child.get_label() for child in children(widget) if isinstance(child, Gtk.Expander)]


def assert_results():
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    render(box, {'status': 'partial', 'values': [{'reconstruction': 'available', 'source': '5'}],
                 'residual': {'reconstruction': 'available', 'source': '?f(1)'},
                 'diagnostics': [{'code': 'pending_lookup', 'message': 'Still pending',
                                  'path': ['caller'], 'variables': ['p0'], 'obligations': ['lookup']} ]})
    assert 'Known output preview; alternatives incomplete' in titles(box), titles(box)
    assert 'Reusable full computation' in titles(box), titles(box)
    assert 'Diagnostics (1)' in titles(box), titles(box)
    render(box, {'status': 'no_outputs', 'values': []})
    assert titles(box) == ['No outputs'], titles(box)
    render(box, {'status': 'success', 'values': [{'reconstruction': 'available', 'source': '{}'}]})
    assert titles(box) == ['Reusable expression'], titles(box)
    render(box, {'status': 'constrained', 'values': [{'reconstruction': 'available', 'source': '?p: guard(p)'}]})
    assert titles(box) == ['Joint reusable expression'], titles(box)
    render(box, {'status': 'stopped', 'residual': {'reconstruction': 'unavailable', 'message': 'not implemented'}})
    assert titles(box) == ['Stopped expression; reconstruction unavailable'], titles(box)
    literal = '<b>plain & selectable</b>'
    render(box, {'status': 'success', 'values': [{'reconstruction': 'available', 'source': literal}]})
    details = next(c for c in children(box) if isinstance(c, Gtk.Expander))
    view = details.get_child().get_first_child()
    assert view.get_text() == literal and not view.get_use_markup()
    assert view.get_selectable()


def assert_diagnostics():
    """Group literal diagnostic payloads in one preference-stable GTK section."""
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    item = {'code': 'pending_lookup', 'message': '<b>Pending & literal</b>',
            'path': ['caller', 'first'], 'variables': ['p0'],
            'obligations': ['lookup obligation']}
    response = {'status': 'success', 'diagnostics': [dict(item) for _ in range(32)]}
    original = json.dumps(response, sort_keys=True)
    preference = {}

    def diagnostic(status, **fields):
        render(box, dict(status=status, **fields), preference)
        sections = [c for c in children(box) if isinstance(c, Gtk.Expander)
                    and c.get_label().startswith('Diagnostics (')]
        assert len(sections) == 1, titles(box)
        details = sections[0]
        content = list(children(details.get_child()))
        assert len(content) == 1 and isinstance(content[0], Gtk.Label), content
        view = content[0]
        assert view.get_selectable() and not view.get_use_markup()
        assert view.get_request_mode() == Gtk.SizeRequestMode.HEIGHT_FOR_WIDTH
        return details, view.get_text()

    details, text = diagnostic(**response)
    assert titles(box) == ['Diagnostics (32)'], titles(box)
    assert text.count(item['message']) == 1 and 'repeated 32 times' in text, text
    assert not details.get_expanded()
    assert json.dumps(response, sort_keys=True) == original, response
    details.set_expanded(True)
    changed_path = dict(item, path=['caller', 'second'])
    details, text = diagnostic('constrained', diagnostics=[item, changed_path])
    assert details.get_expanded(), 'saved diagnostic expansion lost across probes'
    assert titles(box) == ['Diagnostics (2)'], titles(box)
    assert 'caller → first' in text and 'caller → second' in text, text
    assert text.count(item['message']) == 2 and 'repeated' not in text, text
    assert text.count('Unresolved variables: p0') == 2, text
    assert text.count('lookup obligation') == 2, text
    details.set_expanded(False)
    details, text = diagnostic('stopped', diagnostics=[changed_path], diagnostics_truncated=True)
    assert not details.get_expanded(), 'saved collapse lost on stopped probe'
    assert 'Additional diagnostic entries or path frames were omitted.' in text, text
    assert set(preference) == {('diagnostics',)}, preference
    preference.clear()
    for status in ('no_outputs', 'parse_error', 'stopped'):
        details, text = diagnostic(status, message='<fallback & literal>', diagnostics_truncated=True)
        assert details.get_expanded(), status
        assert details.get_label() == 'Diagnostics (1)'
        assert '<fallback & literal>' in text and 'omitted' in text, text
    for status in ('success', 'constrained'):
        details, _ = diagnostic(status, diagnostics=[item])
        assert not details.get_expanded(), status
    details, text = diagnostic('input_error', diagnostics_truncated=True)
    assert details.get_label() == 'Diagnostics (0)' and 'omitted' in text


def assert_highlighting(window):
    buffer = window.source.get_buffer()
    assert isinstance(window.source, GtkSource.View)
    assert buffer.get_language().get_id() == 'exfol'
    # Keep the port in sync with the sandbox's Next keyword set.
    import xml.etree.ElementTree as XML
    keywords = set(e.text for e in XML.parse(ROOT / 'desktop/language-specs/exfol.lang').iter('keyword'))
    sandbox = (ROOT / 'sites/exfol-playground/app.mjs').read_text()
    expected = set(re.findall(r"'([^']+)'", re.search(r'const nextKeywords = \[(.*?)\];', sandbox).group(1)))
    assert keywords == expected, (keywords, expected)
    buffer.set_text('module M { x = ?p; } # comment\ntext = "module";')
    buffer.ensure_highlight(buffer.get_start_iter(), buffer.get_end_iter())
    assert buffer.get_start_iter().get_tags(), 'module keyword has no highlight tag'
    comment = buffer.get_iter_at_offset(buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), True).index('#') + 2)
    assert buffer.iter_has_context_class(comment, 'comment')
    sample = 'collect x from { ?x; }'
    buffer.set_text(sample)
    buffer.ensure_highlight(buffer.get_start_iter(), buffer.get_end_iter())
    for keyword in ('collect', 'from'):
        position = buffer.get_iter_at_offset(sample.index(keyword))
        assert position.get_tags(), f'{keyword} keyword has no highlight tag'
    menu = window.source.get_extra_menu()
    menu_actions = {menu.get_item_attribute_value(index, 'action', None).get_string():
                    menu.get_item_attribute_value(index, 'label', None).get_string()
                    for index in range(menu.get_n_items())}
    assert 'Ctrl+Enter' in menu_actions['win.probe-selection'], menu_actions
    assert menu_actions['win.code-actions'] == 'Code actions…'
    assert menu_actions['win.expand-expression'] == 'Expand selection to expression'
    assert window.lookup_action('probe') is not None
    assert window.owner_application.get_accels_for_action('win.commands')


def assert_comment_editing(window):
    """Exercise the editing action against the real GtkSource undo manager."""
    buffer = window.source.get_buffer()
    def endpoints():
        return tuple(buffer.get_iter_at_mark(mark).get_offset()
                     for mark in (buffer.get_insert(), buffer.get_selection_bound()))
    def select(insert, bound):
        buffer.select_range(buffer.get_iter_at_offset(insert), buffer.get_iter_at_offset(bound))
    def toggle():
        window.activate_action('win.toggle-comments', None)
    def case(source, selected, expected, mapped):
        # set_text is deliberately outside the user action being tested.
        buffer.set_text(source)
        select(*selected)
        toggle()
        assert window.text() == expected, (source, window.text(), expected)
        assert endpoints() == mapped, (endpoints(), mapped)
        assert buffer.get_can_undo(), 'comment toggle did not enter undo history'
        buffer.undo()
        assert window.text() == source, 'one undo did not restore all selected lines'
        buffer.redo()
        assert window.text() == expected
        # Undo/redo need not preserve selection; reselect the mapped endpoints.
        select(*mapped)
        toggle()
        assert window.text() == source, (source, window.text())
        assert endpoints() == selected, (endpoints(), selected)

    case('alpha\nbeta\ngamma', (2, 8), '# alpha\n# beta\ngamma', (4, 12))
    case('alpha\nbeta\ngamma', (8, 2), '# alpha\n# beta\ngamma', (12, 4))
    # An endpoint at the next line's start excludes that line in either direction.
    case('one\ntwo\nthree', (0, 4), '# one\ntwo\nthree', (2, 6))
    case('one\ntwo\nthree', (4, 0), '# one\ntwo\nthree', (6, 2))
    case('  λ = 1;\n\t#existing\n  \n\tζ', (3, 25),
         '  # λ = 1;\n\t# #existing\n  \n\t# ζ', (5, 31))
    case(' # x\n\t# λ', (0, 9), ' x\n\tλ', (0, 5))
    case('  alpha\nbeta', (4, 4), '  # alpha\nbeta', (6, 6))
    buffer.set_text('one\n')
    select(4, 4)
    toggle()
    assert window.text() == 'one\n' and endpoints() == (4, 4)

    # Explicit menu actions work while another widget owns focus; only the
    # accelerator is source-focused. Palette activation restores source focus.
    buffer.set_text('x')
    buffer.place_cursor(buffer.get_start_iter())
    window.source.grab_focus()
    window.update_comment_action()
    assert window.lookup_action('comment-source').get_enabled()
    assert window.owner_application.get_accels_for_action('win.comment-source') == ['<Control>slash']
    for widget in (window.query, window.limit):
        widget.grab_focus()
        window.update_comment_action()
        assert not window.lookup_action('comment-source').get_enabled()
        window.activate_action('win.comment-source', None)
        assert window.text() == 'x', 'source shortcut edited from another input'
    toggle()
    assert window.text() == '# x', 'explicit source menu command was focus-blocked'
    menu = window.source.get_extra_menu()
    menu_actions = {menu.get_item_attribute_value(index, 'action', None).get_string():
                    menu.get_item_attribute_value(index, 'label', None).get_string()
                    for index in range(menu.get_n_items())}
    assert 'Ctrl+/' in menu_actions['win.toggle-comments'], menu_actions
    window.show_commands()
    row = next(row for row in children(window.command_list)
               if row.command_action == 'toggle-comments')
    window.command_list.emit('row-activated', row)
    assert window.text() == 'x', 'palette comment command did not toggle source'
    assert window.source_focused()


def assert_code_action_editing(window):
    from code_actions import SelectionEdit, show_actions
    buffer = window.source.get_buffer()
    buffer.set_text('α = (1)\n')
    buffer.select_range(buffer.get_iter_at_offset(7), buffer.get_iter_at_offset(4))
    snapshot = SelectionEdit(window)
    assert snapshot.apply('42')
    assert window.text() == 'α = 42\n'
    buffer.undo()
    assert window.text() == 'α = (1)\n'
    buffer.redo()
    assert window.text() == 'α = 42\n'
    snapshot.close()
    buffer.select_range(buffer.get_iter_at_offset(6), buffer.get_iter_at_offset(4))
    stale = SelectionEdit(window)
    buffer.place_cursor(buffer.get_start_iter())
    assert not stale.apply('99')
    stale.close()
    buffer.select_range(buffer.get_iter_at_offset(6), buffer.get_iter_at_offset(4))
    stale = SelectionEdit(window)
    buffer.insert(buffer.get_end_iter(), '# changed')
    buffer.undo()
    assert not stale.apply('99'), 'undo must not revive a stale source revision'
    stale.close()
    buffer.select_range(buffer.get_iter_at_offset(6), buffer.get_iter_at_offset(4))
    cancelled = SelectionEdit(window)
    original = window.text()
    show_actions(window, cancelled, {'protocol': 'exfol.code-actions', 'version': 1,
        'status': 'available', 'actions': [{'id': 'test', 'category': 'equivalent-replacement',
        'title': 'Replace', 'replacement': '99', 'status': 'complete',
        'targetStart': 4, 'targetEnd': 6}]})
    action_row = window.code_actions_list.get_first_child()
    previews = [child for child in children(action_row.get_child())
                if isinstance(child, Gtk.Label) and child.has_css_class('monospace')]
    assert len(previews) == 2
    assert all(not child.get_selectable() and not child.get_can_target() for child in previews), \
        'code previews must let pointer events reach their option row'
    window.code_actions_list.select_row(action_row)
    assert window.code_actions_apply.get_sensitive(), 'replacement row could not be selected'
    assert 'Equivalent replacement' in [child.get_label()
        for child in children(action_row.get_child()) if isinstance(child, Gtk.Label)]
    window.code_actions_dialog.close()
    assert window.text() == original, 'cancel changed source'
    buffer.set_text('α = f(1)\n')
    buffer.select_range(buffer.get_iter_at_offset(8), buffer.get_iter_at_offset(5))
    grouped = SelectionEdit(window)
    assert grouped.apply('(42)')
    assert window.text() == 'α = f(42)\n', 'replacement lost adjacent application boundary'
    buffer.undo()
    assert window.text() == 'α = f(1)\n'
    grouped.close()

    # A selectable preview/menu can claim the primary selection and collapse
    # the source selection. Code actions retain their original target safely.
    buffer.set_text('answer = (1);')
    buffer.select_range(buffer.get_iter_at_offset(12), buffer.get_iter_at_offset(9))
    pinned = SelectionEdit(window, track_selection=False)
    show_actions(window, pinned, {'protocol': 'exfol.code-actions', 'version': 1,
        'status': 'available', 'actions': [{'id': 'test', 'category': 'equivalent-replacement',
        'title': 'Replace', 'replacement': '(42)', 'status': 'complete',
        'targetStart': 9, 'targetEnd': 12}]})
    window.code_actions_list.select_row(window.code_actions_list.get_first_child())
    buffer.place_cursor(buffer.get_start_iter())
    assert window.code_actions_apply.get_sensitive(), 'preview focus invalidated the pinned target'
    window.code_actions_apply.emit('clicked')
    assert window.text() == 'answer = (42);', window.text()
    buffer.undo()
    assert window.text() == 'answer = (1);', 'replacement must remain one undo step'
    buffer.select_range(buffer.get_iter_at_offset(12), buffer.get_iter_at_offset(9))
    pinned = SelectionEdit(window, track_selection=False)
    buffer.insert(buffer.get_end_iter(), '# edit')
    assert not pinned.apply('(99)'), 'pinned actions must still reject source edits'
    pinned.close()

    # A binding-name query must preview and replace the backend's whole RHS.
    buffer.set_text('α = (1);')
    buffer.select_range(buffer.get_iter_at_offset(1), buffer.get_start_iter())
    binding = SelectionEdit(window, track_selection=False)
    action = {'id': 'test', 'category': 'equivalent-replacement',
              'title': 'Replace', 'replacement': '(42)', 'status': 'complete',
              'targetStart': 4, 'targetEnd': 7}
    response = {'protocol': 'exfol.code-actions', 'version': 1,
                'status': 'available', 'actions': [action]}
    show_actions(window, binding, response)
    row = window.code_actions_list.get_first_child()
    assert '(1)' in [child.get_label() for child in children(row.get_child())
                     if isinstance(child, Gtk.Label)], 'preview omitted the original RHS'
    window.code_actions_list.select_row(row)
    window.code_actions_apply.emit('clicked')
    assert window.text() == 'α = (42);', 'binding-name action replaced the binder'
    buffer.undo()
    assert window.text() == 'α = (1);'

    for start, end in [(-1, 7), (4, 100), (True, 7), (7, 4), (4, 4)]:
        invalid = SelectionEdit(window, track_selection=False)
        try:
            show_actions(window, invalid, dict(response, actions=[dict(action,
                         targetStart=start, targetEnd=end)]))
        except ValueError:
            pass
        else:
            raise AssertionError(f'invalid backend target accepted: {start}, {end}')
        assert invalid.closed and invalid.start is None
        assert window.text() == 'α = (1);'
    stale = SelectionEdit(window, track_selection=False)
    buffer.insert(buffer.get_end_iter(), '# changed')
    show_actions(window, stale, response)
    window.code_actions_list.select_row(window.code_actions_list.get_first_child())
    assert not window.code_actions_apply.get_sensitive()
    window.code_actions_apply.emit('clicked')
    assert stale.start is None, 'stale source created target marks'
    window.code_actions_dialog.close()
    buffer.undo()

    # Ordinary no-ops and stopped work remain discoverable without inventing an
    # edit. The backend's precise summary is visible and Apply stays disabled.
    for outcome, summary in [('unchanged', 'No further core reduction.'),
                             ('stopped', 'The step limit was reached.'),
                             ('unavailable', 'This specialist evaluator is unavailable.'),
                             ('error', 'Could not parse the selected expression.')]:
        no_edit = SelectionEdit(window, track_selection=False)
        choice = dict(action, replacement=None, status=outcome, reason=summary)
        show_actions(window, no_edit, {'protocol': 'exfol.code-actions', 'version': 1,
            'status': outcome, 'summary': summary, 'actions': [choice]})
        assert window.code_actions_notice.get_label() == summary
        window.code_actions_list.select_row(window.code_actions_list.get_first_child())
        assert not window.code_actions_apply.get_sensitive(), outcome
        original = window.text()
        window.code_actions_apply.emit('clicked')
        assert window.text() == original, outcome
        window.code_actions_dialog.close()

    # Collapsed cursor queries reach the CLI as an empty expression argument.
    buffer.place_cursor(buffer.get_start_iter())
    window.update_selection_action()
    assert window.lookup_action('code-actions').get_enabled()
    original_start = window.start
    calls = []
    window.start = lambda effects, expression, mode: calls.append((effects, expression, mode))
    try:
        window.code_actions()
    finally:
        window.start = original_start
        window.code_action_snapshot.close()
    assert calls == [(False, '', 'code-actions')], calls

    # Authoritative parser ranges are GTK Unicode character offsets; stale
    # replies must not move the cursor or alter text.
    buffer.set_text('α = (1)\n')
    buffer.place_cursor(buffer.get_iter_at_offset(5))
    window.code_action_snapshot = SelectionEdit(window)
    window.apply_expression_range({'protocol': 'exfol.expression-range', 'version': 1,
                                   'status': 'available', 'start': 4, 'end': 7})
    assert window.selected_expression() == '(1)'
    assert window.text() == 'α = (1)\n'
    window.code_action_snapshot = SelectionEdit(window)
    buffer.place_cursor(buffer.get_start_iter())
    window.apply_expression_range({'protocol': 'exfol.expression-range', 'version': 1,
                                   'status': 'available', 'start': 4, 'end': 7})
    assert window.selected_expression() is None



def assert_file_lifecycle(application):
    """Real buffers/dialog responses, with all persistence confined to a fixture."""
    window = desktop.Editor(application)
    window.set_title("Exfol — file lifecycle test")
    state = window.state_file()
    fixture = Path(temporary.name) / 'remembered.exfol'
    fixture.write_text('answer = 42;', encoding='utf-8')
    assert window.load_file(fixture)
    assert not window.source.get_buffer().get_modified()
    restored = desktop.Editor(application)
    restored.set_title("Exfol — restored file test")
    assert restored.path == fixture and restored.text() == 'answer = 42;'
    assert not restored.source.get_buffer().get_modified()
    restored.source.get_buffer().set_text('edits')
    restored.restore_last_file()
    assert restored.text() == 'edits', 'restoration replaced dirty source'
    restored.destroy()
    fixture.unlink()
    missing = desktop.Editor(application)
    assert missing.path is None and missing.text() == ''
    assert missing.status.get_text() != 'Ready'
    missing.destroy()
    state.write_text('{invalid', encoding='utf-8')
    invalid = desktop.Editor(application)
    assert invalid.path is None and invalid.text() == ''
    assert 'Could not restore' in invalid.status.get_text()
    invalid.destroy()
    state.write_text(json.dumps({'last_file': '/invalid\0path'}), encoding='utf-8')
    invalid_path = desktop.Editor(application)
    assert invalid_path.path is None and invalid_path.text() == ''
    assert 'Could not restore' in invalid_path.status.get_text()
    invalid_path.destroy()
    continued = []
    window.path = Path(temporary.name) / 'missing-directory' / 'file.exfol'
    window.source.get_buffer().set_text('unsaved')
    window.confirm_discard(lambda: continued.append(True), closing=True)
    window.unsaved_dialog.response('save')
    assert not continued and not window.closing
    assert window.source.get_buffer().get_modified()
    window.path = None
    window.confirm_discard(lambda: continued.append(True), closing=True)
    window.unsaved_dialog.response('save')
    window.file_chooser.emit('response', Gtk.ResponseType.CANCEL)
    assert window.file_chooser is None
    assert not continued and window.source.get_buffer().get_modified()
    window.path = fixture
    window.confirm_discard(lambda: continued.append(True), closing=True)
    window.unsaved_dialog.response('save')
    assert continued == [True] and fixture.read_text() == 'unsaved'
    assert not window.source.get_buffer().get_modified()
    window.destroy()
    state.unlink()


def assert_native_indentation(window):
    buffer = window.source.get_buffer()
    assert window.source.get_indent_on_tab()
    assert window.word_completion is not None
    buffer.set_text('first\nsecond\nthird')
    buffer.select_range(buffer.get_iter_at_offset(0), buffer.get_iter_at_offset(13))
    window.source.indent_lines(*buffer.get_selection_bounds())
    assert window.text() == '  first\n  second\nthird', window.text()
    buffer.undo()
    assert window.text() == 'first\nsecond\nthird', 'indent must be one undo step'
    window.source.indent_lines(buffer.get_start_iter(), buffer.get_iter_at_offset(13))
    window.source.unindent_lines(buffer.get_start_iter(), buffer.get_iter_at_offset(17))
    assert window.text() == 'first\nsecond\nthird', window.text()
    buffer.undo()
    assert window.text() == '  first\n  second\nthird', 'unindent must be one undo step'


app = Adw.Application(application_id='org.exfol.EditorTests', flags=Gio.ApplicationFlags.NON_UNIQUE)
failures = []
phase = 0
polls = 0
SELECTION_SOURCE = '# λ\nTags = module Tags { tag = new; };\nx = ({Tags.tag => 5})(Tags.tag);\ny = 7;\nz = (\nx\n);'
SELECTION = ' (\nx\n)'
SELECTION_OFFSET = SELECTION_SOURCE.rindex(' (')


def activate(application):
    assert_file_lifecycle(application)
    window = desktop.Editor(application)
    window.set_title("Exfol — desktop test")
    window.path = Path(temporary.name) / 'source.exfol'
    assert_results()
    assert_diagnostics()
    assert_native_indentation(window)
    assert_highlighting(window)
    assert_code_action_editing(window)
    assert not window.stdin.get_sensitive()
    assert window.query.get_sensitive()
    window.set_default_size(1100, 800)
    window.present()
    assert window.raw.get_expanded()
    assert window.input_expander.get_expanded()
    window.raw.set_expanded(False)
    window.input_expander.set_expanded(False)
    layout_heights = {}

    def layout_content(text):
        render(window.results, {'status': 'success', 'values': [
            {'reconstruction': 'available', 'source': text}]}, window.result_expansion)
        window.output.get_buffer().set_text(text)

    def result_view():
        section = next(c for c in children(window.results) if isinstance(c, Gtk.Expander))
        return section, section.get_child().get_first_child()

    def step():
        global phase, polls
        polls += 1
        frame_clock = window.get_frame_clock()
        assert polls < 400, ('desktop checks timed out', phase,
            'window', window.get_width(), window.get_height(),
            'mapped', window.get_mapped(), 'frames',
            frame_clock.get_frame_counter() if frame_clock is not None else None,
            'orientation', window.panes.get_orientation())
        # Presentation/frame allocation is asynchronous on the real compositor.
        # A zero-sized widget is not evidence about the layout being tested.
        if not window.get_mapped() or window.get_width() <= 0:
            return GLib.SOURCE_CONTINUE
        if phase == 0:
            assert_comment_editing(window)
            assert window.panes.get_orientation() == Gtk.Orientation.HORIZONTAL
            for button in (window.probe_button, window.run_button, window.cancel_button):
                assert abs(button.get_width() - button.get_height()) <= 1, (button.get_width(), button.get_height())
            input_x = window.input_expander.compute_bounds(window.result_panel)[1].get_x()
            raw_x = window.raw.compute_bounds(window.result_panel)[1].get_x()
            assert abs(input_x - raw_x) <= 1, (input_x, raw_x)
            assert window.controls.is_ancestor(window.result_panel)
            assert window.input_expander.is_ancestor(window.result_panel)
            assert not window.controls.is_ancestor(window.panes.get_start_child())
            layout_content('5')
            window.raw.set_expanded(True)
            phase = 90
        elif phase in (90, 93):
            if phase == 93 and (window.get_width() > 760 or
                    window.panes.get_orientation() != Gtk.Orientation.VERTICAL):
                return GLib.SOURCE_CONTINUE
            section, view = result_view()
            assert section.get_expanded() and window.raw.get_expanded()
            if not view.get_mapped() or view.get_height() <= 0:
                return GLib.SOURCE_CONTINUE
            layout_heights[phase] = (view.get_height(), window.output_scroll.get_height())
            layout_content('value ' * 1000)
            phase += 1
        elif phase in (91, 94):
            section, view = result_view()
            short = layout_heights[phase - 1]
            assert section.get_expanded() and window.raw.get_expanded()
            if not view.get_mapped() or view.get_height() <= 0:
                return GLib.SOURCE_CONTINUE
            assert view.get_height() > short[0] * 3, ('expanded result did not grow', view.get_height(), short)
            assert window.output_scroll.get_height() > short[1] * 3, ('expanded console did not grow', window.output_scroll.get_height(), short)
            layout_heights[phase] = (view.get_height(), window.output_scroll.get_height())
            if phase == 94:
                window.set_default_size(1100, 800)
                phase = 97
            else:
                layout_content('5')
                phase += 1
        elif phase == 97:
            if window.panes.get_orientation() != Gtk.Orientation.HORIZONTAL:
                return GLib.SOURCE_CONTINUE
            _, view = result_view()
            window.panes.set_position(540)
            phase = 98
        elif phase == 98:
            _, view = result_view()
            narrow = layout_heights[94]
            assert view.get_height() < narrow[0], ('result did not rewrap wider', view.get_height(), narrow)
            layout_content('5')
            phase = 95
        elif phase in (92, 95):
            section, view = result_view()
            long = layout_heights[phase - 1]
            assert view.get_height() < long[0] / 3, ('expanded result did not shrink', view.get_height(), long)
            assert window.output_scroll.get_height() < long[1] / 3, ('expanded console did not shrink', window.output_scroll.get_height(), long)
            if phase == 92:
                window.set_default_size(320, 480)
                phase = 93
            else:
                section.set_expanded(False)
                window.raw.set_expanded(False)
                layout_content('value ' * 1000)
                phase = 96
        elif phase == 96:
            section, _ = result_view()
            assert not section.get_expanded() and not window.raw.get_expanded(), 'content update reset disclosures'
            window.result_expansion.clear()
            render(window.results, {'status': 'success', 'values': []})
            window.output.get_buffer().set_text('')
            window.set_default_size(320, 480)
            phase = 1
        elif phase == 1:
            assert window.get_width() <= 760, ('narrow layout forced wide', window.get_width())
            minimum = window.get_content().measure(Gtk.Orientation.HORIZONTAL, -1)[0]
            assert minimum <= 320, ('narrow content overflows', minimum)
            window.status.set_text('A long status explains stopped evaluation without proving success or failure. ' * 3)
            assert window.get_content().measure(Gtk.Orientation.HORIZONTAL, -1)[0] <= 320
            assert window.panes.get_orientation() == Gtk.Orientation.VERTICAL
            for button in (window.probe_button, window.run_button, window.cancel_button):
                assert abs(button.get_width() - button.get_height()) <= 1
            ys = [b.compute_bounds(window.probe_actions)[1].get_y() for b in
                  (window.probe_button, window.run_button, window.cancel_button)]
            assert len(set(ys)) == 1, ys
            window.show_commands()
            window.command_search.set_text('Probe')
            phase = 11
        elif phase == 11:
            assert window.command_dialog.get_child().measure(Gtk.Orientation.HORIZONTAL, -1)[0] <= 320
            window.command_search.emit('activate')
            assert window.process is None, 'configuring Probe unexpectedly executed work'
            window.source.get_buffer().set_text('x = 5;')
            window.query.set_text('x')
            window.start(False)
            assert not window.stdin.get_sensitive()
            phase = 2
        elif phase == 2 and not window.process:
            raw = window.output.get_buffer()
            report = json.loads(raw.get_text(raw.get_start_iter(), raw.get_end_iter(), True))
            assert report['status'] == 'success', report
            assert report['values'][0]['source'] == '5', report
            assert 'Reusable expression' in titles(window.results)
            assert not window.raw.get_expanded(), 'raw section reopened during a probe'
            assert window.snapshot is None
            assert not window.stale_notice.get_visible()
            saved = window.text()
            window.source.get_buffer().set_text(saved + '\n# changed')
            assert window.stale_notice.get_visible()
            assert window.last_probe_report is not None and window.process is None
            window.source.get_buffer().set_text(saved)
            assert not window.stale_notice.get_visible()
            window.query.set_text('other')
            assert window.stale_notice.get_visible()
            window.query.set_text('x')
            assert not window.stale_notice.get_visible()
            limit = window.limit.get_value_as_int()
            window.limit.set_value(limit + 1)
            assert window.stale_notice.get_visible()
            window.limit.set_value(limit)
            assert not window.stale_notice.get_visible()
            assert not window.spinner.get_visible() and window.spinner_timer is None
            assert not window.input_expander.get_expanded()
            # Close a result, then verify a fresh probe preserves that choice.
            next(c for c in children(window.results) if isinstance(c, Gtk.Expander)).set_expanded(False)
            # A source selection uses module bindings, not the query entry.
            source = SELECTION_SOURCE
            window.source.get_buffer().set_text(source)
            buffer = window.source.get_buffer()
            buffer.select_range(buffer.get_iter_at_offset(SELECTION_OFFSET), buffer.get_iter_at_offset(SELECTION_OFFSET + len(SELECTION)))
            window.query.set_text('y')
            window.source.grab_focus()
            assert window.source.get_extra_menu() is not None
            assert window.lookup_action('probe-selection').get_enabled()
            window.activate_action('win.probe', None)
            assert window.last_probe_expression == ' (\nx\n)'
            assert not window.lookup_action('probe-selection').get_enabled()
            phase = 21
        elif phase == 21 and not window.process:
            assert window.last_probe_report['values'][0]['source'] == '5', window.last_probe_report
            assert not next(c for c in children(window.results) if isinstance(c, Gtk.Expander)).get_expanded()
            window.query.set_text('unrelated')
            assert not window.stale_notice.get_visible(), 'selection result depends on unrelated query'
            window.query.set_text('y')
            # Focusing the explicit query wins over the lingering source selection.
            window.query.grab_focus()
            # Entry focus can claim GTK's primary selection; restore the source
            # selection while the query stays focused to exercise precedence.
            buffer = window.source.get_buffer()
            buffer.select_range(buffer.get_iter_at_offset(SELECTION_OFFSET), buffer.get_iter_at_offset(SELECTION_OFFSET + len(SELECTION)))
            window.activate_action('win.probe', None)
            assert window.last_probe_expression == 'y'
            phase = 22
        elif phase == 22 and not window.process:
            assert window.last_probe_report['values'][0]['source'] == '7', window.last_probe_report
            window.source.grab_focus()
            buffer = window.source.get_buffer()
            buffer.select_range(buffer.get_iter_at_offset(SELECTION_OFFSET), buffer.get_iter_at_offset(SELECTION_OFFSET + len(SELECTION)))
            window.activate_action('win.probe-selection', None)
            assert window.last_probe_expression == ' (\nx\n)'
            phase = 23
        elif phase == 23 and not window.process:
            assert window.last_probe_report['values'][0]['source'] == '5', window.last_probe_report
            assert window.query.get_text() == 'y', 'probing a selection overwrote the query'
            buffer = window.source.get_buffer()
            buffer.place_cursor(buffer.get_start_iter())
            assert not window.lookup_action('probe-selection').get_enabled()
            window.source.grab_focus()
            window.activate_action('win.probe', None)
            assert window.last_probe_expression == 'y', 'no-selection fallback ignored query'
            phase = 24
        elif phase == 24 and not window.process:
            assert window.last_probe_report['values'][0]['source'] == '7', window.last_probe_report
            window.source.get_buffer().set_text('M=module M{accept={1=>7};};')
            window.query.set_text('M.accept(2)')
            window.start(False)
            phase = 25
        elif phase == 25 and not window.process:
            report = window.last_probe_report
            assert report['status'] == 'no_outputs', report
            assert report['diagnostics'] == [], report
            assert not any(title.startswith('Diagnostics (') for title in titles(window.results)), titles(window.results)
            assert 'No outputs' in titles(window.results), titles(window.results)
            window.query.set_text('(?f=>f(3))(free)')
            window.start(False)
            phase = 26
        elif phase == 26 and not window.process:
            report = window.last_probe_report
            assert report['status'] == 'stopped', report
            assert report['residual']['reconstruction'] == 'available', report
            assert 'Reusable stopped expression' in titles(window.results), titles(window.results)
            assert 'No outputs' not in titles(window.results), titles(window.results)
            window.source.get_buffer().set_text((ROOT / 'test/next-probe/local-declarations.exfol').read_text())
            window.query.set_text('answer')
            window.start(False)
            phase = 27
        elif phase == 27 and not window.process:
            report = window.last_probe_report
            assert report['status'] == 'success', report
            assert report['values'][0]['source'] == '3', report
            window.source.get_buffer().set_text((ROOT / 'desktop/flatpak/smoke-io.exfol').read_text())
            window.start(True)
            assert window.stdin.get_sensitive()
            assert not window.input_expander.get_expanded(), 'run reset input section preference'
            window.input_expander.set_expanded(True)
            window.stdin.set_text('desktop input')
            window.send_input()
            phase = 3
        elif phase == 3 and not window.input_busy:
            window.send_eof()
            assert not window.stdin.get_sensitive()
            phase = 4
        elif phase == 4 and not window.process:
            buffer = window.output.get_buffer()
            text = buffer.get_text(buffer.get_start_iter(), buffer.get_end_iter(), True)
            assert 'desktop input' in text, text
            window.start(True)
            window.cancel()
            phase = 5
        elif phase == 5 and not window.process:
            assert window.cancelled
            assert window.snapshot is None
            assert not window.stdin.get_sensitive()
            assert window.query.get_sensitive()
            # Stress only the driver/display boundary, not an Exfol algorithm.
            # Complete a near-cap stream, then cancel its still-running writer.
            window.output.get_buffer().set_text('')
            window.output_bytes = 0
            window.cancelled = False
            window.stop_reason = None
            window.raw.set_expanded(True)
            amount = min(desktop.OUTPUT_BYTES, 2097152)
            writer = ('import sys,time; '
                      f'sys.stdout.write(("x"*63+"\\n")*({amount}//64)+"x"*({amount}%64)); '
                      'sys.stdout.flush(); time.sleep(30)')
            window.process = Gio.Subprocess.new([sys.executable, '-c', writer], Gio.SubprocessFlags.STDOUT_PIPE)
            window.set_busy(True, True)
            window.read_output(window.process, True, [])
            phase = 50
        elif phase == 50 and window.output_bytes == min(desktop.OUTPUT_BYTES, 2097152):
            assert window.output.get_buffer().get_char_count() == window.output_bytes
            assert window.raw.get_expanded(), 'streaming reset console preference'
            window.cancel()
            phase = 51
        elif phase == 51 and not window.process:
            assert window.cancelled and window.status.get_text() == 'Cancelled'
            # Malformed protocol output must not reopen a user-collapsed section.
            window.raw.set_expanded(False)
            window.output_bytes = 0
            window.output.get_buffer().set_text('')
            window.cancelled = False
            window.stop_reason = None
            window.process = Gio.Subprocess.new(
                [sys.executable, '-c', "print('plain diagnostic')"], Gio.SubprocessFlags.STDOUT_PIPE)
            window.set_busy(True)
            window.read_output(window.process, False, [])
            phase = 6
        elif phase == 6 and not window.process:
            assert not window.raw.get_expanded(), 'malformed output reset expansion state'
            output = window.output.get_buffer()
            assert 'plain diagnostic' in output.get_text(output.get_start_iter(), output.get_end_iter(), True)
            assert 'Could not read probe response' in window.status.get_text()
            # Exercise delayed activity and intentional cancellation separately
            # from malformed protocol reporting. This child is a protocol stub.
            window.cancelled = False
            window.probe_protocol_error = None
            window.probe_summary = None
            window.process = Gio.Subprocess.new(
                [sys.executable, '-c', 'import time; time.sleep(30)'], Gio.SubprocessFlags.STDOUT_PIPE)
            window.set_busy(True)
            window.read_output(window.process, False, [])
            phase = 7
        elif phase == 7 and window.spinner.get_visible():
            assert window.spinner.get_spinning()
            window.cancel()
            phase = 8
        elif phase == 8 and not window.process:
            assert window.status.get_text() == 'Cancelled', window.status.get_text()
            assert not window.spinner.get_visible() and window.spinner_timer is None
            print('PASS: menu hint, snapshot freshness, activity/error feedback, adaptive controls, preferences and real probe/I/O')
            window.destroy()
            application.quit()
            return GLib.SOURCE_REMOVE
        return GLib.SOURCE_CONTINUE

    def checked():
        try:
            return step()
        except Exception as error:
            failures.append(error)
            window.cancel()
            window.destroy()
            application.quit()
            return GLib.SOURCE_REMOVE
    GLib.timeout_add(100, checked)

def guarded_activate(application):
    try:
        activate(application)
    except Exception as error:
        failures.append(error)
        application.quit()

app.connect('activate', guarded_activate)
try:
    app.run(None)
finally:
    temporary.cleanup()
if failures:
    raise failures[0]
if phase != 8:
    raise AssertionError('desktop test did not complete')
