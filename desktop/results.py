"""Presentation of the versioned probe response; no evaluator semantics live here."""
from gi.repository import Gtk

LABELS = {
    'success': 'Successful outputs', 'constrained': 'Constrained solution space',
    'partial': 'Known outputs; computation incomplete', 'no_outputs': 'No outputs',
    'parse_error': 'Parse diagnostic', 'input_error': 'Input diagnostic',
    'refused': 'Evaluation refused', 'resource_stop': 'Cooperative resource stop',
    'implementation_error': 'Implementation error', 'stopped': 'Stopped computation',
}
SUMMARIES = {
    'partial': 'Some results are known; work remains.',
    'stopped': 'Evaluation stopped with work remaining.',
    'constrained': 'Results retain their constraints.',
    'success': 'Evaluation complete.',
    'no_outputs': 'No outputs.',
}


def clear(box):
    while box.get_first_child():
        box.remove(box.get_first_child())


def section(box, title, text, copy_source=None, expanded=True, expansion=None, key=None):
    details = Gtk.Expander(label=title, expanded=(expansion.get(key, expanded)
                                               if expansion is not None else expanded))
    if expansion is not None:
        def remember(widget, _):
            expansion[key] = widget.get_expanded()
        details.connect('notify::expanded', remember)
    details.add_css_class("card")
    content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6,
                      margin_start=12, margin_end=12, margin_top=8, margin_bottom=12)
    view = Gtk.TextView(editable=False, monospace=True, wrap_mode=Gtk.WrapMode.WORD_CHAR,
                        top_margin=6, bottom_margin=6, left_margin=6, right_margin=6)
    view.get_buffer().set_text(text or '')
    content.append(view)
    if copy_source is not None:
        copy = Gtk.Button(icon_name='edit-copy-symbolic', tooltip_text='Copy expression', halign=Gtk.Align.START)
        copy.update_property([Gtk.AccessibleProperty.LABEL], ['Copy expression'])
        copy.connect('clicked', lambda _: box.get_clipboard().set(copy_source))
        content.append(copy)
    details.set_child(content)
    box.append(details)


def render(box, response, expansion=None):
    """Retain preview/full-work and constrained/stopped distinctions from Probe."""
    clear(box)
    status = response.get('status')
    summary = Gtk.Label(label=SUMMARIES.get(status, 'See diagnostics.'),
                        xalign=0, wrap=True)
    box.append(summary)
    for index, value in enumerate(response.get('values', [])):
        available = value.get('reconstruction') == 'available'
        title = ('Known output preview; alternatives incomplete' if status == 'partial' else
                 'Joint reusable expression' if status == 'constrained' else 'Reusable expression')
        if not available:
            title = 'Successful value; reconstruction unavailable'
        section(box, title, value.get('source') or value.get('message'),
                value.get('source') if available else None, expansion=expansion, key=('value', index))
    residual = response.get('residual')
    if residual:
        available = residual.get('reconstruction') == 'available'
        title = 'Reusable full computation' if status == 'partial' else 'Reusable stopped expression'
        section(box, title if available else 'Stopped expression; reconstruction unavailable',
                residual.get('source') or residual.get('message'),
                residual.get('source') if available else None, expansion=expansion, key=('residual',))
    for item in response.get('diagnostics', []):
        lines = [item.get('message', '')]
        if item.get('path'):
            lines.append(' → '.join(item['path']))
        if item.get('variables'):
            lines.append('Unresolved variables: ' + ', '.join(map(str, item['variables'])))
        lines.extend(item.get('obligations', []))
        section(box, 'Diagnostic · ' + item.get('code', ''), '\n'.join(lines), expansion=expansion, key=('diagnostic', item.get('code', '')))
    if response.get('diagnostics_truncated'):
        section(box, 'Diagnostic limit', 'Additional diagnostic entries or path frames were omitted.', expansion=expansion, key=('truncated',))
    if response.get('message') and not response.get('diagnostics'):
        section(box, 'Diagnostic', response['message'], expansion=expansion, key=('message',))
    if status == 'no_outputs':
        section(box, 'No outputs', '∅', expansion=expansion, key=('empty',))
    return LABELS.get(status, 'Unknown response')
