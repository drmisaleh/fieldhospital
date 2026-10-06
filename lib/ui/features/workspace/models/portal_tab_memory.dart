/// What a portal tab remembers that its URL should not carry.
///
/// A portal's filters (date, clinic, list, grouping) live in its URL, so a
/// link, a refresh and a restart all land on the same view. Some things do
/// not belong there: the search box, which is usually a patient's name and
/// would end up in the browser history of a shared workstation, how far down
/// the list the clinician had scrolled, and which groups they folded away.
/// They are kept here, one per portal tab, by [TabsController], and go when
/// the tab closes or the user signs out. Nothing here is written to the
/// device.
class PortalTabMemory {
  /// Text in the portal's search box.
  String search = '';

  /// Groups the clinician folded away in the portal's list, by the portal's
  /// own keys for them.
  final Set<String> folded = {};

  final Map<String, double> _offsets = {};

  /// Where the scrollable named [id] was left, or 0.
  double offset(String id) => _offsets[id] ?? 0;

  void setOffset(String id, double offset) => _offsets[id] = offset;
}
