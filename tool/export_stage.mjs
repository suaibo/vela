// node tool/export_stage.mjs [path to Chrome or Chromium]
// Export the real first render, not a screenshot of the surrounding Flutter UI.
import {execFile} from 'node:child_process';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {promisify} from 'node:util';

const browser = process.argv[2] ?? (process.platform === 'win32'
  ? 'C:/Program Files/Google/Chrome/Application/chrome.exe' : 'chromium');
const assets = new URL('../assets/stage/', import.meta.url);
const read = name => readFile(new URL(name, assets), 'utf8');
const dir = await mkdtemp(join(tmpdir(), 'vela-stage-'));
try {
  // Inline the two local modules so the exporter needs no web server or network.
  const moduleUrl = source => 'data:text/javascript;base64,' + Buffer.from(source).toString('base64');
  const engine = (await read('vela_3d.js')).replace('./vendor/three.module.min.js',
    moduleUrl(await read('vendor/three.module.min.js')));
  const page = (await read('index.html')).replace('./vela_3d.js', moduleUrl(engine))
    .replace('width: 100vw;', 'width: 540px;').replace('height: 100vh;', 'height: 248px;')
    .replace('<head>', `<head><script>
      window.requestAnimationFrame = callback => { window.renderIdle = callback; return 1; };
    </script>`)
    .replace('</body>', `<script type="module">
      window.renderIdle(performance.now());
      document.body.textContent = document.querySelector('canvas').toDataURL('image/png');
    </script></body>`);
  const path = join(dir, 'poster.html');
  await writeFile(path, page);
  for (const theme of ['dark', 'light']) {
    const {stdout} = await promisify(execFile)(browser, [
      '--headless=new', '--no-first-run', '--no-default-browser-check',
      '--user-data-dir=' + join(dir, theme), '--force-device-scale-factor=2',
      '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--dump-dom',
      pathToFileURL(path).href + '?theme=' + theme,
    ], {windowsHide:true, maxBuffer: 12 * 1024 * 1024, timeout: 90000});
    const data = stdout.match(/data:image\/png;base64,([A-Za-z0-9+/=]+)/);
    if (!data) throw new Error('No WebGL frame for ' + theme);
    const png = Buffer.from(data[1], 'base64');
    if (png.readUInt32BE(16) !== 1080 || png.readUInt32BE(20) !== 496 ||
        png.length < 30000) throw new Error('Unexpected stage dimensions or blank frame');
    await writeFile(new URL('harbor-' + theme + '.png', assets), png);
    console.log(theme, png.length);
  }
} finally {
  await rm(dir, {recursive:true, force:true, maxRetries:5});
}
