/// Whether the page is in the background. The browser keeps it current; a
/// lost connection is tried less often then.
abstract final class PageActivity {
  static bool hidden = false;
}
