import React, { useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';

/*
 * Desert Ranger — the game page, and the save keeper.
 *
 * A Rive file cannot write to disk, so this page stores the save:
 *   - The file folds all progress into one JSON string, `saveData`, and
 *     rewrites it whenever progress changes (coins, unlocks, best scores,
 *     settings, player name).
 *   - On load we put the stored text back into `saveData` and fire
 *     `loadSave`. The file writes nothing before that, so a fresh page can
 *     never overwrite a real save with defaults.
 *   - From then on every change to `saveData` goes to localStorage.
 *
 * The .riv must be a signed build (`npm run desert:publish`): web runtimes
 * reject unsigned scripts.
 */
const SAVE_KEY = 'desert-ranger.save.v1';
const RIV_URL = '/desert-ranger.riv';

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
    console.warn('[Desert Ranger] Could not store the save:', e);
  }
}

export default function DesertRangerPage() {
  const canvasRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return undefined;

    RuntimeLoader.setWasmUrl('/rive.wasm');
    RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
    RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

    let saveProp = null;
    const rive = new Rive({
      src: RIV_URL,
      canvas,
      artboard: 'Home',
      stateMachines: 'Ranger',
      autoplay: true,
      autoBind: false,
      layout: new Layout({ fit: Fit.Contain, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        const vm = rive.viewModelByName('Ranger');
        const vmi = vm ? vm.defaultInstance() : null;
        if (!vmi) {
          setStatus('error');
          setMessage('The file has no Ranger view model.');
          return;
        }
        rive.bindViewModelInstance(vmi);

        // 1. hand the stored save to the file, 2. tell it to load
        saveProp = vmi.string('saveData');
        if (saveProp) saveProp.value = readSave();
        const load = vmi.trigger('loadSave');
        if (load) load.trigger();

        // 3. keep every later save
        if (saveProp) {
          saveProp.on(() => writeSave(saveProp.value));
        }
        canvas.focus();
        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load the game. Build a signed file with "npm run desert:publish" ' +
            '(web runtimes reject unsigned scripts). ' + (typeof err === 'string' ? err : '')
        );
      },
    });

    const onResize = () => rive.resizeDrawingSurfaceToCanvas();
    window.addEventListener('resize', onResize);
    return () => {
      window.removeEventListener('resize', onResize);
      if (saveProp) saveProp.off();
      rive.cleanup();
    };
  }, []);

  return (
    <main
      style={{
        position: 'fixed',
        inset: 0,
        background: '#F6F0E6',
        // keep the scene clear of the floating showcase nav at the bottom
        paddingBottom: 'calc(80px + env(safe-area-inset-bottom))',
        boxSizing: 'border-box',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
      }}
    >
      <canvas
        ref={canvasRef}
        tabIndex={0}
        aria-label="Desert Ranger game. Keyboard: A and D move, W and S aim, K or Space jumps, J fires, Escape pauses."
        onPointerDown={(e) => e.currentTarget.focus()}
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
          {status === 'loading' ? 'Loading Desert Ranger…' : message}
        </div>
      )}
    </main>
  );
}
