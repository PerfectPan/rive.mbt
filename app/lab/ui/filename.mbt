///|
fn file_label(
  name : String,
  identity~ : String,
  label? : @html.Html,
  prefix~ : String = "",
  info? : String,
) -> @html.Html {
  let compact = name.length() <= 20
  let text = match label {
    Some(node) => node
    None => @html.span(prefix + name)
  }
  let content = if compact {
    text
  } else {
    // Why: the browser retains open state when a new file reuses the same details node.
    let keyed : Map[String, @html.Html] = Map([])
    keyed[identity + "/" + name] = @html.details(
      class="group/file min-w-0 max-w-full [&:not([open])>summary>*]:line-clamp-1",
      @html.summary(
        title=name,
        class="flex min-h-6 min-w-0 items-baseline gap-2 pr-1 break-all *:min-w-0 " +
          "after:size-[7px] after:shrink-0 after:-translate-y-[3px] after:rotate-45 after:border-r-[1.5px] after:border-b-[1.5px] after:border-muted " +
          "group-open/file:after:-rotate-135 motion-safe:after:transition-[rotate] motion-safe:after:duration-140",
        text,
      ),
    )
    @html.div(
      class="min-w-0 max-w-full grow basis-28 has-[details[open]]:basis-full",
      keyed,
    )
  }
  match info {
    None => content
    Some(detail) =>
      @html.div(class="text-caption", [
        content,
        @html.text(if compact { " · " + detail } else { detail }),
      ])
  }
}
