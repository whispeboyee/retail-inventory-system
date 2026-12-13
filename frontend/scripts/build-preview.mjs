import { readFile, writeFile } from 'node:fs/promises'

const built = new URL('../dist/preview/index.html', import.meta.url)
const output = new URL('../商店进销存管理系统_预览.html', import.meta.url)
const html = await readFile(built, 'utf8')
const script = html.match(/<script\b[^>]*\bsrc="(\.\/assets\/[^"/]+\.js)"[^>]*><\/script>/)
const stylesheet = html.match(/<link\b[^>]*\brel="stylesheet"[^>]*\bhref="(\.\/assets\/[^"/]+\.css)"[^>]*>/)
if (!script || !stylesheet) throw new Error('预览构建缺少脚本或样式。')

const [js, css] = await Promise.all([script, stylesheet].map(([, path]) => readFile(new URL(path, built), 'utf8')))
const standalone = html
  .replace(script[0], () => `<script type="module">${js.replace(/<\/script/gi, '<\\/script')}</script>`)
  .replace(stylesheet[0], () => `<style>${css.replace(/<\/style/gi, '<\\/style')}</style>`)
  .replace('<title>商店进销存管理系统</title>', '<title>商店进销存管理系统 · 离线预览</title>')
  .replace('<meta name="retail-mode" content="preview" />', '<meta name="retail-mode" content="preview" />\n    <meta http-equiv="Content-Security-Policy" content="connect-src \'none\'; base-uri \'none\'; form-action \'none\'" />')

await writeFile(output, standalone, 'utf8')
