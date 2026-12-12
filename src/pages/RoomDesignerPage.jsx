import React, { useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';

/*
 * Room Designer: the page around the isometric room, and its save keeper.
 *
 * The Rive file keeps the whole room as one JSON string, `design`, and
 * rewrites it after every change. A Rive file cannot touch the browser, so
 * this page does the rest:
 *   - Restore: a share link (`?d=` base64url JSON) wins, else localStorage.
 *     The text goes into `load`; the file decodes it and replaces the starter
 *     room. A broken design is ignored and the file says so in `status`.
 *   - Save: every change to `design` goes to localStorage.
 *   - Share: the `share` trigger builds a link holding the design.
 *   - Export PNG: the `exportPng` trigger sets `exporting`, which hides the
 *     top bar, panel and selection; we draw one frame, read the canvas and
 *     download it, then set `exporting` back.
 *
 * The .riv must be a signed build (`npm run room:publish`): web runtimes
 * reject unsigned scripts.
 */
const SAVE_KEY = 'room-designer.design.v1';
const RIV_URL = '/room-designer.riv';

function readSave() {
  try {
    return window.localStorage.getItem(SAVE_KEY) || '';
  } catch {
    return '';
  }
}

function writeSave(text) {
  try {
    window.localStorage.setItem(SAVE_KEY, text);
  } catch (e) {
    console.warn('[Room Designer] Could not store the design:', e);
  }
}

function toBase64Url(text) {
  const bytes = new TextEncoder().encode(text);
  let bin = '';
  bytes.forEach((b) => {
    bin += String.fromCharCode(b);
  });
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function fromBase64Url(code) {
  try {
    const b64 = code.replace(/-/g, '+').replace(/_/g, '/');
    const bin = atob(b64 + '==='.slice((b64.length + 3) % 4));
    const bytes = Uint8Array.from(bin, (c) => c.charCodeAt(0));
    return new TextDecoder().decode(bytes);
  } catch {
    return '';
  }
}

function sharedDesign() {
  const params = new URLSearchParams(window.location.search);
  const code = params.get('d');
  if (!code) return '';
  // drop the code from the address bar so a reload uses the saved room
  params.delete('d');
  const rest = params.toString();
  window.history.replaceState({}, '', window.location.pathname + (rest ? `?${rest}` : ''));
  return fromBase64Url(code);
}

const nextFrame = () => new Promise((r) => requestAnimationFrame(() => r()));

export default function RoomDesignerPage() {
  const canvasRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return undefined;

    RuntimeLoader.setWasmUrl('/rive.wasm');
    RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
    RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

    const offs = [];
    let alive = true;
    const rive = new Rive({
      src: RIV_URL,
      canvas,
      artboard: 'Room',
      stateMachines: 'Room',
      autoplay: true,
      autoBind: false,
      layout: new Layout({ fit: Fit.Layout, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('Room');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no Room view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);

        const design = vmi.string('design');
        const load = vmi.string('load');
        const say = vmi.string('status');
        const exporting = vmi.boolean('exporting');
        const tell = (text) => {
          if (say) say.value = text;
        };

        // 1. restore: a share link first, else the saved room
        const fromLink = sharedDesign();
        const text = fromLink || readSave();
        if (load && text) load.value = text;
        if (fromLink) tell('Opened a shared room');

        // 2. keep every later change
        // The change event can miss a value the file sets on its first frame
        // (a design from a share link), so a cheap check backs it up.
        if (design) {
          let saved = readSave();
          const keep = () => {
            const now = design.value;
            if (now && now !== saved) {
              saved = now;
              writeSave(now);
            }
          };
          design.on(keep);
          const timer = window.setInterval(keep, 1000);
          window.addEventListener('pagehide', keep);
          offs.push(() => {
            design.off(keep);
            window.clearInterval(timer);
            window.removeEventListener('pagehide', keep);
            keep();
          });
        }

        // 3. share link
        const share = vmi.trigger('share');
        if (share) {
          const onShare = async () => {
            const code = design && design.value ? toBase64Url(design.value) : '';
            const url = `${window.location.origin}${window.location.pathname}?d=${code}`;
            try {
              if (navigator.share && matchMedia('(pointer: coarse)').matches) {
                await navigator.share({ title: 'My room', url });
                tell('Link shared');
              } else {
                await navigator.clipboard.writeText(url);
                tell('Link copied');
              }
            } catch (e) {
              if (e && e.name === 'AbortError') return;
              window.prompt('Copy this link to share your room:', url);
            }
          };
          share.on(onShare);
          offs.push(() => share.off(onShare));
        }

        // 4. PNG export of the room alone
        const exportPng = vmi.trigger('exportPng');
        if (exportPng && exporting) {
          let busy = false;
          const onExport = async () => {
            if (busy) return;
            busy = true;
            exporting.value = true;
            // let the file hide its chrome and relayout before we read pixels
            await nextFrame();
            await nextFrame();
            await nextFrame();
            let url = '';
            try {
              rive.drawFrame();
              url = canvas.toDataURL('image/png');
            } catch (e) {
              console.warn('[Room Designer] Export failed:', e);
            }
            exporting.value = false;
            busy = false;
            if (!alive) return;
            if (!url || url.length < 1000) {
              tell('Export failed, try again');
              return;
            }
            const a = document.createElement('a');
            a.href = url;
            a.download = 'my-room.png';
            document.body.appendChild(a);
            a.click();
            a.remove();
            tell('Saved my-room.png');
          };
          exportPng.on(onExport);
          offs.push(() => exportPng.off(onExport));
        }

        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load the room. Build a signed file with "npm run room:publish" ' +
            '(web runtimes reject unsigned scripts). ' + (typeof err === 'string' ? err : '')
        );
      },
    });

    const onResize = () => rive.resizeDrawingSurfaceToCanvas();
    window.addEventListener('resize', onResize);
    return () => {
      alive = false;
      window.removeEventListener('resize', onResize);
      offs.forEach((off) => off());
      rive.cleanup();
    };
  }, []);

  return (
    <main
      style={{
        position: 'fixed',
        inset: 0,
        background: '#F5EFE4',
        // keep the room clear of the floating showcase nav at the bottom
        paddingBottom: 'calc(80px + env(safe-area-inset-bottom))',
        boxSizing: 'border-box',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
      }}
    >
      <canvas
        ref={canvasRef}
        aria-label="Isometric room designer. Add furniture from the catalog, drag it into place, and select it to turn, recolor or delete."
        style={{ width: '100%', height: '100%', outline: 'none', touchAction: 'none' }}
      />
      {status !== 'ready' && (
        <div
          role="status"
          style={{
            position: 'absolute',
            maxWidth: 520,
            padding: '20px 24px',
            borderRadius: 16,
            background: 'rgba(255,252,246,0.96)',
            color: '#1B4D4B',
            font: '600 16px/1.5 Outfit, system-ui, sans-serif',
            textAlign: 'center',
            boxShadow: '0 8px 30px rgba(60,40,20,0.15)',
          }}
        >
          {status === 'loading' ? 'Loading the room…' : message}
        </div>
      )}
    </main>
  );
}
