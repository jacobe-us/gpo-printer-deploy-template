# Builds index.html from README.md so the two never drift.
# Usage: python tools/build_guide.py README.md index.html "Page title"
# Requires: pip install markdown
import markdown, sys, re, html
src, out, title = sys.argv[1], sys.argv[2], sys.argv[3]
body = markdown.markdown(open(src).read(), extensions=['tables','fenced_code'])
# Turn README blockquotes into callouts
body = body.replace('<blockquote>','<aside class="note">').replace('</blockquote>','</aside>')
page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>
<style>
:root {{ --bg:#f7f8fa; --card:#ffffff; --text:#1d2330; --muted:#5b6474; --line:#e3e6ec;
        --accent:#0b5cad; --code:#f0f2f5; --note:#eef5ff; --noteline:#0b5cad; }}
@media (prefers-color-scheme: dark) {{
  :root:not([data-theme="light"]) {{ --bg:#14171c; --card:#1c2027; --text:#e6e9ef; --muted:#a3abb9;
        --line:#2c323c; --accent:#6aa9ff; --code:#252a33; --note:#1d2a3d; --noteline:#6aa9ff; }}
}}
:root[data-theme="dark"] {{ --bg:#14171c; --card:#1c2027; --text:#e6e9ef; --muted:#a3abb9;
        --line:#2c323c; --accent:#6aa9ff; --code:#252a33; --note:#1d2a3d; --noteline:#6aa9ff; }}
* {{ box-sizing:border-box; }}
body {{ margin:0; background:var(--bg); color:var(--text);
       font:16px/1.65 "Segoe UI", system-ui, -apple-system, Roboto, sans-serif; }}
main {{ max-width:860px; margin:0 auto; padding:32px 16px 64px; }}
h1 {{ font-size:1.9rem; line-height:1.25; margin:0 0 12px; }}
h2 {{ font-size:1.35rem; margin:40px 0 12px; padding-top:20px; border-top:1px solid var(--line); }}
h3 {{ font-size:1.1rem; margin:28px 0 8px; color:var(--accent); }}
p, li {{ color:var(--text); }}
a {{ color:var(--accent); }}
code {{ background:var(--code); padding:1px 6px; border-radius:4px;
       font:0.88em/1.5 Consolas, "Cascadia Mono", monospace; overflow-wrap:anywhere; }}
pre {{ background:var(--code); border:1px solid var(--line); border-radius:8px;
      padding:14px 16px; overflow-x:auto; }}
pre code {{ background:none; padding:0; overflow-wrap:normal; }}
table {{ width:100%; border-collapse:collapse; margin:12px 0 20px; background:var(--card);
        border:1px solid var(--line); border-radius:8px; overflow:hidden; display:block; overflow-x:auto; }}
th, td {{ text-align:left; padding:10px 12px; border-bottom:1px solid var(--line); vertical-align:top; }}
th {{ font-weight:600; background:var(--code); }}
tr:last-child td {{ border-bottom:none; }}
aside.note {{ margin:16px 0; padding:12px 16px; background:var(--note);
             border-left:4px solid var(--noteline); border-radius:6px; }}
aside.note p {{ margin:6px 0; }}
em {{ color:var(--muted); }}
@media print {{ body {{ background:#fff; }} pre, table {{ break-inside:avoid; }} }}
</style>
</head>
<body>
<main>
{body}
</main>
</body>
</html>
"""
open(out,'w').write(page)
