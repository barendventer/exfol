"""Desktop boundary checks with the real GTK widgets and native evaluator.

Run through scripts/dev desktop-test. A graphical session is required; fixtures
are temporary, and native I/O only echoes supplied input without writing files.
"""
import json
import os
from pathlib import Path
import re
import sys
import tempfile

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
    assert 'Diagnostic · pending_lookup' in titles(box), titles(box)
    render(box, {'status': 'no_outputs', 'values': []})
    assert titles(box) == ['No outputs'], titles(box)
    render(box, {'status': 'success', 'values': [{'reconstruction': 'available', 'source': '{}'}]})
    assert titles(box) == ['Reusable expression'], titles(box)
    render(box, {'status': 'constrained', 'values': [{'reconstruction': 'available', 'source': '?p: guard(p)'}]})
    assert titles(box) == ['Joint reusable expression'], titles(box)
    render(box, {'status': 'stopped', 'residual': {'reconstruction': 'unavailable', 'message': 'not implemented'}})
    assert titles(box) == ['Stopped expression; reconstruction unavailable'], titles(box)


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
    menu = window.source.get_extra_menu()
    assert 'Ctrl+Enter' in menu.get_item_attribute_value(0, 'label', None).get_string()
    assert window.lookup_action('probe') is not None
    assert window.owner_application.get_accels_for_action('win.commands')


app = Adw.Application(application_id='org.exfol.EditorTests', flags=Gio.ApplicationFlags.NON_UNIQUE)
failures = []
temporary = tempfile.TemporaryDirectory(prefix='exfol-desktop-test-')
phase = 0
polls = 0
SELECTION_SOURCE = '# λ\nTags = module Tags { tag = new; };\nx = ({Tags.tag => 5})(Tags.tag);\ny = 7;\nz = (\nx\n);'
SELECTION = ' (\nx\n)'
SELECTION_OFFSET = SELECTION_SOURCE.rindex(' (')


def activate(application):
    window = desktop.Editor(application)
    window.path = Path(temporary.name) / 'source.exfol'
    assert_results()
    assert_highlighting(window)
    assert not window.stdin.get_sensitive()
    assert window.query.get_sensitive()
    window.set_default_size(1100, 800)
    window.present()
    assert window.raw.get_expanded()
    assert window.input_expander.get_expanded()
    window.raw.set_expanded(False)
    window.input_expander.set_expanded(False)

    def step():
        global phase, polls
        polls += 1
        assert polls < 400, 'desktop checks timed out'
        if phase == 0:
            assert window.panes.get_orientation() == Gtk.Orientation.HORIZONTAL
            for button in (window.probe_button, window.run_button, window.cancel_button):
                assert abs(button.get_width() - button.get_height()) <= 1, (button.get_width(), button.get_height())
            input_x = window.input_expander.compute_bounds(window.result_panel)[1].get_x()
            raw_x = window.raw.compute_bounds(window.result_panel)[1].get_x()
            assert abs(input_x - raw_x) <= 1, (input_x, raw_x)
            assert window.controls.is_ancestor(window.result_panel)
            assert window.input_expander.is_ancestor(window.result_panel)
            assert not window.controls.is_ancestor(window.panes.get_start_child())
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
            assert any(d['code'] == 'proved_mismatch' for d in report['diagnostics']), report
            assert 'Diagnostic · proved_mismatch' in titles(window.results), titles(window.results)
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
            # Malformed protocol output must not reopen a user-collapsed section.
            window.raw.set_expanded(False)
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
