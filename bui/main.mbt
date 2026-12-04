///|
/// A narrow prototype of Wei on BUI.
///
/// The important part is not the widget set — a transcript, a field and a button —
/// but the ownership split. MoonBit owns the conversation and drives BUI's main
/// thread through `moonbitlang/async`'s external-loop hook; BUI owns only pixels
/// and input. No browser, no second runtime, no UI state in C.

///|
priv struct Prototype {
  transcript : BKNode
  status : BKNode
  send : BKNode
  lines : Array[String]
  mut streaming : Bool
  mut busy : Bool
  mut stop_requested : Bool
  mut session : @core.Session
  session_path : String
  cwd : String
  settings : @core.AppSettings
  base_url : String
}

///|
fn Prototype::render(self : Prototype) -> Unit {
  let out = StringBuilder()
  for line in self.lines {
    out.write_string(line)
    out.write_string("\n\n")
  }
  set_str(self.transcript, "value", out.to_string())
  // `yview` is BUI's shared scrolling protocol: 1.0 is the end of the content.
  set_num(self.transcript, "yview", 1.0)
}

///|
fn Prototype::say(self : Prototype, line : String) -> Unit {
  self.lines.push(line)
  self.render()
}

///|
fn Prototype::begin_reply(self : Prototype) -> Unit {
  self.lines.push("Wei\n")
  self.streaming = true
  self.render()
}

///|
fn Prototype::reply_delta(self : Prototype, delta : String) -> Unit {
  if !self.streaming {
    self.begin_reply()
  }
  let last = self.lines.length() - 1
  self.lines[last] = self.lines[last] + delta
  self.render()
}

///|
fn Prototype::end_reply(self : Prototype) -> Unit {
  self.streaming = false
}

///|
fn Prototype::set_status(self : Prototype, text : String) -> Unit {
  set_str(self.status, "text", text)
}

///|
fn Prototype::set_busy(self : Prototype, busy : Bool) -> Unit {
  self.busy = busy
  set_str(self.send, "text", if busy { "停止" } else { "发送" })
}

///|
fn api_key(settings : @core.AppSettings) -> String {
  let env_key = match @env.get_env_var("DEEPSEEK_API_KEY") {
    Some(value) => value
    None => ""
  }
  match @core.choose_api_key(env_key, settings.saved_api_key) {
    Some(choice) => choice.key
    None => ""
  }
}

///|
async fn Prototype::run_prompt(self : Prototype, prompt : String) -> Unit {
  if self.busy {
    self.say("系统\n上一条消息还在处理。")
    return
  }
  self.say("你\n\{prompt}")
  let key = api_key(self.settings)
  if key == "" {
    self.say(
      "系统\n需要 DeepSeek API Key。设置 DEEPSEEK_API_KEY 后重新打开。",
    )
    return
  }
  self.set_busy(true)
  self.stop_requested = false
  self.set_status("正在等待模型…")
  let tools = @core.tools_for_mode(self.settings.tool_mode)
  let instructions = @core.choose_instructions(
      self.settings,
      @platform.workspace_agents_md(self.cwd),
    ).text
  let system_prompt = @core.build_system_prompt(
    self.cwd,
    tools,
    mode=self.settings.tool_mode,
    instructions~,
  )
  let model = @core.default_model()
  let context = @agent.AgentContext::new(
    session=self.session,
    session_path=self.session_path,
    cwd=self.cwd,
    api_key=key,
    system_prompt~,
    tools~,
    model=model.id,
    base_url=self.base_url,
    pricing=model.pricing,
    context_window=model.context_window,
  )
  let limits = @core.choose_limits(None, None, None, self.settings)
  let started = @env.now().reinterpret_as_int64()
  let on_commit : async (@core.Session) -> Unit = committed => {
    self.session = committed
  }
  let finished = @agent.run_turn(
    context,
    prompt,
    started,
    max_rounds=limits.max_rounds.value.to_int(),
    max_cost=limits.max_cost.value,
    max_seconds=limits.max_seconds.value.to_int(),
    on_delta=event => {
      match event {
        @core.Text(delta~) => self.reply_delta(delta)
        @core.Thinking(delta~) => ignore(delta)
      }
    },
    should_stop=() => self.stop_requested,
    on_tool=tool => {
      self.end_reply()
      self.say("工具 \{tool.name}\n\{tool.output}")
      self.set_status("正在运行工具 \{tool.name}…")
    },
    on_retry=attempt => {
      match attempt {
        Some(_) => self.set_status("连接失败，正在重试…")
        None => self.set_status("正在等待模型…")
      }
    },
    on_commit~,
  ) catch {
    err => {
      self.end_reply()
      self.set_busy(false)
      self.set_status("失败")
      self.say("系统\n这轮对话失败：\{@core.error_text(err)}")
      return
    }
  }
  self.session = finished.session
  self.end_reply()
  self.set_busy(false)
  let stopped = self.stop_requested
  self.stop_requested = false
  let outcome = if stopped { "已停止" } else { "完成" }
  self.set_status(
    "\{outcome} · \{finished.model_calls} 次模型调用 · \{finished.tool_calls} 次工具调用",
  )
}

///|
fn pack(
  parent : BKNode,
  node : BKNode,
  side : Int,
  fill : Int,
  expand : Int,
) -> BKNode {
  bui_node_add(parent, node)
  bui_pack(node, side, fill, expand)
  node
}

///|
fn labeled(
  parent : BKNode,
  type_ : String,
  side : Int,
  fill : Int,
  expand : Int,
) -> BKNode {
  pack(parent, node(type_), side, fill, expand)
}

///|
fn open_session(root : String, cwd : String) -> (@core.Session, String) {
  let now = @env.now().reinterpret_as_int64()
  let id = @core.new_entry_id()
  let path = @core.session_file_path(root, cwd, now, id)
  let header : @core.SessionHeader = {
    id,
    timestamp: @core.format_iso_utc(now),
    cwd,
    parent_session: None,
    version: Some(3),
  }
  (@core.Session::new(header, []), path)
}

///|
async fn start() -> Unit {
  let bui_loop = BuiLoop::{ open: true, }
  @async.set_external_event_loop(bui_loop)
  @platform.install_login_path()
  // Build the native window before the first await. `set_external_event_loop` is
  // still early enough here; after this point BUI's pump is the event loop the
  // async runtime polls through.
  let root = node("frame")
  set_num(root, "padding", 10.0)
  set_num(root, "spacing", 8.0)

  let title = labeled(root, "label", 0, 1, 0)
  set_str(title, "text", "Wei Agent · MoonBit + BUI")
  set_num(title, "bold", 1.0)

  let status = labeled(root, "label", 0, 1, 0)
  set_str(status, "text", "就绪")

  let composer = labeled(root, "frame", 1, 1, 0)
  set_num(composer, "spacing", 6.0)
  let input = labeled(composer, "text", 2, 1, 1)
  set_str(input, "placeholder", "输入消息，回车发送")
  // Text fields only report Return when they opt into events.
  set_num(input, "events", 1.0)
  let send = labeled(composer, "button", 3, 0, 0)
  set_str(send, "text", "发送")

  let transcript = labeled(root, "textarea", 0, 3, 1)
  set_num(transcript, "rows", 24.0)
  set_num(transcript, "font_scale", 1.0)

  let ctx = bui_context_new(root)
  bui_install_events(ctx)
  let encoded_title = bytes("Wei Agent · MoonBit + BUI")
  let window = bui_window_new(
    ctx,
    encoded_title,
    encoded_title.length(),
    760,
    560,
  )
  bui_window_show(window)

  let cwd = @platform.current_dir()
  let home = match @platform.home_dir() {
    Some(value) => value
    None => cwd
  }
  let settings = @platform.load_settings(home)
  let (session, session_path) = open_session("\{home}/.wei/bui-sessions", cwd)
  let app = Prototype::{
    transcript,
    status,
    send,
    lines: [],
    streaming: false,
    busy: false,
    stop_requested: false,
    session,
    session_path,
    cwd,
    settings,
    base_url: match @env.get_env_var("DEEPSEEK_BASE_URL") {
      Some(value) => value
      None => "https://api.deepseek.com"
    },
  }
  app.say(
    "系统\nMoonBit 逻辑 + BUI 原生窗口。输入一条消息开始。",
  )
  if api_key(settings) == "" {
    app.say("系统\n还没有检测到 DEEPSEEK_API_KEY。")
  }
  if @env.get_env_var("WEI_BUI_SELFTEST") is Some(_) {
    bui_focus_node(ctx, input)
    key(ctx, "你", "")
    key(ctx, "好", "")
    key(ctx, "", "Return")
  }

  @async.with_task_group(group => {
    if @env.get_env_var("WEI_BUI_STOPTEST") is Some(_) {
      ignore(
        group.spawn(() => {
          @async.sleep(200)
          bui_emit_click(send)
        }),
      )
    }
    while bui_loop.open {
      while bui_next_event() != 0 {
        let source = bui_event_node()
        let clicked_send = bui_same_node(source, send) != 0
        let submitted_input = bui_same_node(source, input) != 0
        if clicked_send && app.busy {
          app.stop_requested = true
          app.set_status("正在停止…")
        } else if (clicked_send || submitted_input) && !app.busy {
          let prompt = get_str(input, "value").trim().to_owned()
          if prompt != "" {
            set_str(input, "set_value", "")
            @platform.ensure_session(session_path, session.header)
            ignore(group.spawn(() => app.run_prompt(prompt)))
          }
        }
      }
      @async.sleep(5)
    }
  })
}

///|
fn main {
  @async.run_async_main(start)
}
