#!/usr/bin/env python3
"""Build localized pages and copy only verified, paired desktop releases."""
import argparse,hashlib,html,json,re,shutil,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2];SITE=ROOT/'website'
site_commit=subprocess.check_output(['git','-C',str(ROOT),'rev-parse','HEAD'],text=True).strip()
asset_version=site_commit[:12]
def version_assets(text):
 return re.sub(r'((?:href|src)="[^"]*?)(style\.css|app\.js|stats\.js|app-icon\.png|assets/(?:zh|en)/[\w-]+\.png)(")',lambda m:m[1]+m[2]+'?v='+asset_version+m[3],text)
p=argparse.ArgumentParser();p.add_argument('--hosting',choices=['cloudflare','nginx'],default='cloudflare');p.add_argument('--releases',type=Path,required=True);p.add_argument('--screenshots',type=Path,default=ROOT/'docs/screenshots/v1.18.1');p.add_argument('--preview-screenshots',type=Path,help='Explicitly labeled development-preview captures; never changes download metadata');args=p.parse_args()
release=args.releases.resolve()
arm=json.loads((release/'release-manifest-arm64.json').read_text());intel=json.loads((release/'release-manifest.json').read_text())
assert arm['source_commit']==intel['source_commit'] and arm['version']==intel['version']
preview=args.preview_screenshots.resolve() if args.preview_screenshots else None
if preview:
 assert preview.is_dir() and (preview/'README.md').is_file(), 'Preview captures need a documented source'
 assert re.fullmatch(r'v\d+\.\d+\.\d+',preview.name), 'Preview capture directory must identify its version'
# Keep the newest documented capture no later than the downloadable release.
# A release without new screenshots must not restore an older panel layout.
release_version=tuple(map(int,arm['version'].split('.')))
capture_roots=[]
for candidate in (ROOT/'docs/screenshots').iterdir():
 match=re.fullmatch(r'v(\d+)\.(\d+)\.(\d+)',candidate.name)
 if candidate.is_dir() and match and tuple(map(int,match.groups()))<=release_version:
  capture_roots.append((tuple(map(int,match.groups())),candidate))
capture_roots=[directory for _,directory in sorted(capture_roots,reverse=True)]
capture_root=preview or (capture_roots[0] if capture_roots else args.screenshots)
screenshot_version=capture_root.name[1:] if re.fullmatch(r'v\d+\.\d+\.\d+',capture_root.name) else arm['version']
has_allowances=tuple(map(int,screenshot_version.split('.')))>=(1,18,31)
dashboard_views=['display','device']
has_widget_editor=tuple(map(int,screenshot_version.split('.'))) >= (1,18,34)
if has_widget_editor:dashboard_views.append('widget-editor')
has_dashboard_views=tuple(map(int,screenshot_version.split('.'))) >= (1,18,33)
storage_views=['care','space','care-selection','space-start']
has_storage=tuple(map(int,screenshot_version.split('.'))) >= (1,18,32)
verification=['python3',str(ROOT/'scripts/verify-release-assets.py'),str(release),'--version',arm['version'],'--commit',arm['source_commit']]
if release_version >= (1,18,35):verification.append('--require-developer-id')
subprocess.run(verification,check=True)
if arm['signing']=='developer-id' and arm['notarized']:
 signing_en="Signed with Developer ID and notarized by Apple. macOS may ask for confirmation on first launch."
 signing_zh="已使用 Developer ID 签名并通过 Apple 公证。首次打开时，macOS 可能要求确认。"
else:
 signing_en="This build uses ad-hoc signing without Apple notarization. macOS may report an unverified developer."
 signing_zh="采用临时签名，未经 Apple 公证，macOS 可能提示无法验证开发者。"
dist=SITE/'dist'
if dist.exists():shutil.rmtree(dist)
dist.mkdir()
for name in ['style.css','app.js','stats.js']:shutil.copy2(SITE/name,dist/name)
credit='<p class="geo-credit"><a href="https://db-ip.com">IP Geolocation by DB-IP</a></p>' if args.hosting=='nginx' else ''
translation=re.compile(r'<([a-z0-9]+)([^>]*\bdata-en="([^"]*)"[^>]*\bdata-zh="([^"]*)"[^>]*)>.*?</\1>',re.S)
for lang in ['en','zh']:
 for page in ['', 'support', 'privacy']:
  source=SITE/(page+'/index.html' if page else 'index.html');text=source.read_text()
  text=text.replace('__SIGNING_EN__',signing_en).replace('__SIGNING_ZH__',signing_zh)
  if not has_widget_editor:
   text=re.sub(r'<button [^>]*id="zoom-widget-editor"[^>]*>.*?</button>', '', text)
  if not has_dashboard_views:
   text=re.sub(r'<button [^>]*data-screen="(?:display|device)"[^>]*>.*?</button>', '', text)
  if not has_storage:
   text=re.sub(r'<section id="cleanup-guide">.*?</section>', '', text, flags=re.S)
   text=re.sub(r'<button [^>]*data-screen="(?:space|care)"[^>]*>.*?</button>', '', text)
  if not has_allowances:
   text=re.sub(r'<button [^>]*data-screen="allowances"[^>]*>.*?</button>', '', text)
  if release_version<(1,18,31):
   text=text.replace('blob/v__PUBLIC_VERSION__/docs/AGENT-QUOTAS.md','blob/main/docs/AGENT-QUOTAS.md')
  if args.hosting=='cloudflare':
   text=text.replace('our server looks up your IP address in a local DB-IP country database','Cloudflare processes your IP address and provides an approximate country or region').replace('This lookup does not send your IP to DB-IP.','The website and downloads are hosted on Cloudflare. Requests pass through its network; app sensor readings are not sent to it.').replace('服务器使用本地 DB-IP 国家或地区数据库判断访问 IP','Cloudflare 处理访问 IP 并提供大致国家或地区').replace('查询不会将 IP 发送给 DB-IP。','官网与下载由 Cloudflare 托管，请求会经过其网络；不会向其发送应用传感器读数。')
  if args.hosting=='cloudflare':
   text=text.replace('The hosting server keeps standard access and error logs for operation and troubleshooting. These can include IP address, request time, requested path, response status and browser information. Site-specific logs rotate daily and are retained for up to 14 days.','Cloudflare delivers the website and downloads and processes request metadata for delivery and security under its privacy policy. We do not collect app sensor readings through the website.').replace('托管服务器保留用于运行与排错的访问及错误日志，可能包含 IP 地址、请求时间、访问路径、响应状态和浏览器信息。本站专用日志每日轮转，最多保留 14 天。','Cloudflare 提供网站与软件下载，并依据其隐私政策处理用于内容分发和安全的请求元数据。我们不通过官网收集应用传感器读数。')
  text=translation.sub(lambda m:'<'+m[1]+m[2]+'>'+html.unescape(m[3 if lang=='en' else 4])+'</'+m[1]+'>',text)
  text=text.replace('lang="en"',f'lang="{"zh-CN" if lang=="zh" else "en"}"',1)
  for manifest in [arm,intel]:text=text.replace(f"showmac-1.18.0-macOS-{manifest['architecture']}.zip",manifest['archive'])
  text=text.replace('1.18.0',arm['version']).replace('Build 266','Build '+arm['build']).replace('build 266','build '+arm['build'])
  text=text.replace('__PUBLIC_VERSION__',arm['version']).replace('__SCREENSHOT_VERSION__',screenshot_version)
  text=text.replace('__CAPTURE_LABEL_EN__',('Development preview '+screenshot_version if preview else 'Version '+screenshot_version)+' · sample data').replace('__CAPTURE_LABEL_ZH__',('开发预览 '+screenshot_version if preview else '版本 '+screenshot_version)+' · 示例数据')
  # Resolve every local file from the localized page, including support/privacy.
  depth=2 if page else 1;prefix='../'*depth
  def url(m):
   attr,value=m[1],m[2]
   if value.startswith(('#','http:','https:','mailto:','data:')):return m[0]
   while value.startswith('../'):value=value[3:]
   if value.startswith('./'):value=value[2:]
   if value=='' or value.startswith(('#','?')):value=f'{lang}/'+value
   elif value.startswith(('support/','privacy/')):value=f'{lang}/'+value
   return f'{attr}="{prefix}{value}"'
  text=re.sub(r'(href|src)="([^"]*)"',url,text)
  text=text.replace('assets/en/','assets/'+lang+'/')
  if lang=='zh':
   text=text.replace('Skip to content','跳至正文').replace('ShowMac — Mac monitoring, network speed and token usage','ShowMac — Mac 实时监测、网速与 Token 统计').replace('Support — ShowMac','支持 — ShowMac').replace('Privacy policy — ShowMac','隐私政策 — ShowMac')
   text=text.replace('Customizable menu bar monitoring, fan scenes, electricity and local AI token statistics. Free and open source for Intel and Apple Silicon Macs.','用 ShowMac 在 Mac 状态栏监测网速、温度、风扇和用电，按天或模型查看本机 AI Token 用量。免费开源，支持 Intel 和 Apple Silicon。')
   text=text.replace('aria-label="Main navigation"','aria-label="主导航"').replace('aria-label="At a glance"','aria-label="功能概览"').replace('aria-label="ShowMac home"','aria-label="ShowMac 首页"')
   text=text.replace('aria-label="Illustration of customizable menu bar components"','aria-label="带双向网速的状态栏示例"').replace('alt="ShowMac live dashboard"','alt="ShowMac 实时监测"')
   text=text.replace('aria-label="Menu bar example with CPU usage, temperature, upload and download speeds"','aria-label="显示 CPU 使用率、温度和双向网速的菜单栏示例"')
   text=text.replace('aria-label="切换到中文">中文','aria-label="Switch to English">EN').replace('aria-label="Explore the app"','aria-label="切换界面预览"').replace('aria-label="Enlarge screenshot"','aria-label="放大截图"')
  canonical='https://show-mac.cc/'+lang+'/'+(page+'/' if page else '')
  seo=f'<link rel="canonical" href="{canonical}"><link rel="alternate" hreflang="en" href="https://show-mac.cc/en/{page+"/" if page else ""}"><link rel="alternate" hreflang="zh-CN" href="https://show-mac.cc/zh/{page+"/" if page else ""}">'
  text=text.replace('</head>',seo+'</head>').replace('</body>',credit+'</body>')
  target=dist/lang/page;target.mkdir(parents=True,exist_ok=True);(target/'index.html').write_text(version_assets(text))
# Static previews have the same default-location mechanism as production, with browser language fallback.
(dist/'index.html').write_text(version_assets('<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>showmac</title><script src="app.js" defer></script></head><body><p><a href="en/">English</a> · <a href="zh/">中文</a></p></body></html>'))
for page in ['support','privacy']:
 target=dist/page;target.mkdir();(target/'index.html').write_text(version_assets('<!doctype html><html lang="en"><head><meta charset="utf-8"><script src="../app.js" defer></script><title>showmac</title></head><body><a href="../en/'+page+'/">English</a> · <a href="../zh/'+page+'/">中文</a></body></html>'))
assets=dist/'assets';assets.mkdir();shutil.copy2(ROOT/'Resources/AppIcon.png',assets/'app-icon.png')
def capture_source(lang,name):
 if preview:return preview/lang/name
 return next((folder/lang/name for folder in capture_roots if (folder/lang/name).is_file()),args.screenshots/lang/name)

for lang in ['en','zh']:
 target=assets/lang;target.mkdir()
 names=['overview-dark','overview-light','thermal-control','sensors','status-panel-dark','status-panel-light']
 if release_version>=(1,18,11):names+=['electricity-dark','electricity-light']
 if release_version>=(1,18,14):names+=['token-usage-dark','token-usage-light']
 if has_dashboard_views:names+=[name+'-'+theme for name in dashboard_views for theme in ['light','dark']]
 if has_storage:names+=[name+'-'+theme for name in storage_views for theme in ['light','dark']]
 if has_allowances:names+=['allowance-settings-dark','allowance-settings-light']
 for name in names:
  filename=name+'.png'
  shutil.copy2(capture_source(lang,filename),target/filename)
 # Only older releases lack separate captures for some themes.
 for name in ['network','thermal-control','sensors','settings']:
  for theme in ['light','dark']:
   filename=name+'-'+theme+'.png'
   source=capture_source(lang,filename)
   if not source.is_file() and release_version<(1,18,29):
    fallback='overview-'+theme if name=='network' else name
    source=capture_source(lang,fallback+'.png')
   shutil.copy2(source,target/filename)
# Keep screenshots tied to the native fixture records for the new gallery.
if tuple(map(int,screenshot_version.split('.')))>=(1,18,29):
 manifest=json.loads((capture_root/'capture.json').read_text())
 assert manifest['version']==screenshot_version and manifest['sampleData'] and not manifest['hardwareWrites']
 if screenshot_version==arm['version']:assert str(manifest['build'])==str(arm['build']), 'Capture and download build numbers differ'
 gallery=['token-usage','network','overview','thermal-control','sensors','electricity','settings','status-panel']
 if has_dashboard_views:
  gallery.extend(dashboard_views)
  assert hashlib.sha256((assets/'app-icon.png').read_bytes()).hexdigest()==manifest['iconSha256'], 'App icon mismatch'
 if has_storage:gallery.extend(storage_views)
 if has_allowances:gallery.append('allowance-settings')
 for lang in ['en','zh']:
  for name in gallery:
   for theme in ['dark','light']:
    path=lang+'/'+name+'-'+theme+'.png'
    assert hashlib.sha256((assets/path).read_bytes()).hexdigest()==manifest['images'][path]['sha256'], 'Capture mismatch: '+path
downloads=dist/'downloads';downloads.mkdir()
for file in release.iterdir():
 if file.is_file():shutil.copy2(file,downloads/file.name)
(downloads/'SHA256SUMS-all.txt').write_text((release/'SHA256SUMS.txt').read_text().rstrip()+'\n'+(release/'SHA256SUMS-arm64.txt').read_text())
builds={}
for manifest in [arm,intel]:
 archive=downloads/manifest['archive'];builds[manifest['architecture']]={'file':archive.name,'bytes':archive.stat().st_size,'sha256':hashlib.sha256(archive.read_bytes()).hexdigest()}
metadata={'version':arm['version'],'build':arm['build'],'minimumMacOS':arm['minimum_macos'],'sourceCommit':arm['source_commit'],'siteCommit':site_commit,'signing':arm['signing'],'notarized':arm['notarized'],'builds':builds}
metadata['screenshotVersion']=screenshot_version
metadata['screenshotIsPreview']=bool(preview)
(dist/'release.json').write_text(json.dumps(metadata,indent=2)+'\n')
(dist/'robots.txt').write_text('User-agent: *\nAllow: /\nSitemap: https://show-mac.cc/sitemap.xml\nSitemap: https://show-mac.cc/sitemap.txt\n')
urls=[f'https://show-mac.cc/{lang}/{page}' for lang in ['en','zh'] for page in ['','support/','privacy/']]
(dist/'sitemap.xml').write_text('<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'+''.join('<url><loc>'+u+'</loc></url>' for u in urls)+'</urlset>')
(dist/'sitemap.txt').write_text('\n'.join(urls)+'\n',encoding='utf-8')
if args.hosting=='cloudflare':
 shutil.copy2(SITE/'cloudflare/worker.mjs',dist/'_worker.js')
 shutil.copy2(SITE/'cloudflare/headers',dist/'_headers')
 (dist/'_routes.json').write_text(json.dumps({'version':1,'include':['/*'],'exclude':['/assets/*','/downloads/*','/style.css','/app.js','/stats.js']}))
print('Built static site:',dist,'hosting:',args.hosting)
