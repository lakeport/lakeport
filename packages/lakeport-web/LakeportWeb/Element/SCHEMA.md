Structural schema 3

The outer Raw framing remains version 2; all Wire2 request, reply, rejection and
snapshot schemaVersion fields are 3. No schema2 reader is retained.

Term constructor registry: NativeValue=0, balanced Sequence=1, ElementEvent=2,
Content=3, CompleteProps=4, ValueWrite=5, FocusCommand=6. Sequence tags are
empty=0, leaf=1, branch=2, with midpoint splitting. All ordinary variable lists
and recursive NativeArray/NativeObject collections use this sequence encoding.
Objects retain ordered pairs, including duplicate keys. Integers retain the full
Int domain.

Content tags: container=0, button=1, input=2, image=3, svg=4, nativeView=5,
atomic text=6, link=7, select=8, option=9, optgroup=10, label=11, form=12,
dialog=13, hr=14.
- Container tags are 0..29 in Core declaration order:
  div(0), span(1), header(2), section(3), main(4), aside(5), footer(6), nav(7),
  h1(8), h2(9), h3(10), p(11), article(12), ul(13), ol(14), li(15), table(16),
  thead(17), tbody(18), tfoot(19), tr(20), th(21), td(22), h4(23), h5(24),
  h6(25), code(26), pre(27), fieldset(28), legend(29).
- Text tags are 0..9: span(0), h1(1), h2(2), h3(3), p(4), h4(5), h5(6), h6(7),
  code(8), pre(9).
- Input modes are singleLine=0, multiline=1. Input is the exact record
  [value, unit field, error?, placeholder, mode, inputExtras?], where
  inputExtras? is none when all extended fields are at their default values and
  some [inputType(0..11), checked, indeterminate, min?, max?, step?, required,
  readOnly, autoComplete?, name?, form?] otherwise. InputType indices are
  text(0), password(1), email(2), number(3), search(4), tel(5), url(6), date(7),
  checkbox(8), radio(9), range(10), file(11).
- Link (7): [href, target(0..3: _self,_blank,_parent,_top), rel?].
- Select (8): [value, name?, multiple, required, form?, error?].
- Option (9): [value, selected, disabled].
- OptGroup (10): [label, disabled].
- Label (11): [htmlFor?].
- Form (12): [noValidate, valid?].
- Dialog (13): [isOpen, modal].
- Hr (14): unit.

ElementEvent tags are 0..19: click(0), pointerDown..pointerCancel(1..4),
keyDown(5), keyUp(6), focus(7), blur(8), scroll(9), touchStart..touchCancel(10..13),
pan(14), pinch(15), swipe(16), change(17, string payload), submit(18, unit),
close(19, unit).

An exact record [a,b,...] means pair(a,pair(b,...pair(last,unit))).
CompleteProps is ctor(4,0,record[content,label,enabled,bindings,router,flip,
presentation,draggable,dropZone,a11y]).
- RouterProps is [url, canGoBack, title?] (none = no app override, some "" =
  explicit empty title).
- A11yProps is none when all 17 fields are none, and otherwise
  some [id?, role?(0..66), tabIndex?(Int), ariaLabel?, ariaLabelledBy?,
  ariaDescribedBy?, ariaExpanded?, ariaSelected?, ariaChecked?(0..2),
  ariaPressed?(0..2), ariaDisabled?, ariaHidden?, ariaLive?(0..2), ariaModal?,
  ariaControls?, ariaCurrent?(0..6), focusCommand?].
- FocusCommand is ctor(6,0,string(id)) for focus and ctor(6,1,string(id)) for blur.
- Presentation is the exact record [className,ordered styleVars pairs,ordered
  dataAttrs pairs]. Typed optional IDs retain Nat encoding; Entry2 projection
  checks present values below 2^32.
Image width/height remain Option String. Existing typed image/SVG/native,
router/flip and event fields are retained without normalization.

createElement (0x261a): numbers=[nodeId], texts=[], payload=full CompleteProps.
setElement (0x261b): numbers=[nodeId], texts=[], payload=pair(full CompleteProps,
ValueWrite). Structural.putValueWrite encodes preserve as ctor(5,0,unit), write(v)
as ctor(5,1,string(v)). There is no extra operation payload wrapper.

Structural.parseProps and parseEvent require exact re-encoding, rejecting
noncanonical sequence balancing, noncanonical default InputExtras/empty A11yProps,
unknown tags, wrong shapes and duplicate subscriptions. Handler and field types
erase only to Unit. Universal inverse proofs cover all finite recursive native
values, order and duplicate keys. Physical DataCodec depth/size limits are
checked on actual payload Terms during Entry2 projection. No authored list-width
cap or second style admission exists.

Kernel codec proofs and generated Lean frames do not establish that C/JNI/JS or
platform setters obey these semantics. Their correspondence and execution
receipts remain separate evidence.
