///|
#external
pub type BKNode

///|
#external
pub type BKContext

///|
#external
pub type BKWindow

///|
#borrow(type_)
extern "C" fn bui_node_new(type_ : Bytes, type_len : Int) -> BKNode = "bui_node_new"

///|
extern "C" fn bui_node_add(parent : BKNode, child : BKNode) -> Unit = "bui_node_add"

///|
#borrow(key, value)
extern "C" fn bui_set_str_ffi(
  node : BKNode,
  key : Bytes,
  key_len : Int,
  value : Bytes,
  value_len : Int,
) -> Unit = "bui_set_str"

///|
#borrow(key)
extern "C" fn bui_set_num_ffi(
  node : BKNode,
  key : Bytes,
  key_len : Int,
  value : Double,
) -> Unit = "bui_set_num"

///|
#borrow(key)
extern "C" fn bui_get_bytes(node : BKNode, key : Bytes, key_len : Int) -> Bytes = "bui_get_bytes"

///|
extern "C" fn bui_pack(
  node : BKNode,
  side : Int,
  fill : Int,
  expand : Int,
) -> Unit = "bui_pack"

///|
extern "C" fn bui_context_new(root : BKNode) -> BKContext = "bui_context_new"

///|
extern "C" fn bui_install_events(ctx : BKContext) -> Unit = "bui_install_events"

///|
extern "C" fn bui_next_event() -> Int = "bui_next_event"

///|
extern "C" fn bui_event_node() -> BKNode = "bui_event_node"

///|
extern "C" fn bui_emit_click(node : BKNode) -> Unit = "bui_emit_click"

///|
extern "C" fn bui_same_node(a : BKNode, b : BKNode) -> Int = "bui_same_node"

///|
extern "C" fn bui_focus_node(ctx : BKContext, node : BKNode) -> Unit = "bui_focus_node"

///|
#borrow(text, keysym)
extern "C" fn bui_key_ffi(
  ctx : BKContext,
  text : Bytes,
  text_len : Int,
  keysym : Bytes,
  keysym_len : Int,
) -> Unit = "bui_key"

///|
#borrow(title)
extern "C" fn bui_window_new(
  ctx : BKContext,
  title : Bytes,
  title_len : Int,
  width : Int,
  height : Int,
) -> BKWindow = "bui_window_new"

///|
extern "C" fn bui_window_show(window : BKWindow) -> Unit = "bui_window_show"

///|
extern "C" fn bui_window_wake() -> Unit = "bui_window_wake"

///|
extern "C" fn bui_poll_turn(timeout_ms : Int) -> Int = "bui_poll_turn"

///|
fn bytes(text : String) -> Bytes {
  @utf8.encode(text)
}

///|
fn node(type_ : String) -> BKNode {
  let encoded = bytes(type_)
  bui_node_new(encoded, encoded.length())
}

///|
fn set_str(node : BKNode, key : String, value : String) -> Unit {
  let k = bytes(key)
  let v = bytes(value)
  bui_set_str_ffi(node, k, k.length(), v, v.length())
}

///|
fn set_num(node : BKNode, key : String, value : Double) -> Unit {
  let k = bytes(key)
  bui_set_num_ffi(node, k, k.length(), value)
}

///|
fn get_str(node : BKNode, key : String) -> String {
  let k = bytes(key)
  @utf8.decode_lossy(bui_get_bytes(node, k, k.length()))
}

///|
pub struct BuiLoop {
  mut open : Bool
}

///|
pub impl @external_loop_integration.ExternalEventLoop for BuiLoop with fn poll(
  self,
  timeout?,
) {
  let ms = match timeout {
    Some(value) => value
    None => -1
  }
  self.open = bui_poll_turn(ms) != 0
}

///|
pub impl @external_loop_integration.ExternalEventLoop for BuiLoop with fn get_wakeup_callback_for_foreign_thread(
  _self,
) {
  () => bui_window_wake()
}

///|
pub impl @external_loop_integration.ExternalEventLoop for BuiLoop with fn terminate(
  _self,
) {
  ()
}

///|
fn key(ctx : BKContext, text : String, keysym : String) -> Unit {
  let t = bytes(text)
  let k = bytes(keysym)
  bui_key_ffi(ctx, t, t.length(), k, k.length())
}
