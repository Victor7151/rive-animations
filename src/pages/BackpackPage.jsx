import React, { useEffect, useRef, useState } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';

/*
 * Ranger Pack — drag the zip pull to unzip the backpack and the gear springs out.
 *
 * Everything happens inside the .riv (the zip, the bending panel, the gear,
 * the hover cards and the sounds are driven by its AnimaScript). The page
 * only hosts it.
 *
 * Rebuild the file with `npm run backpack:publish`.
 */
const RIV_URL = '/backpack-reveal.riv';

export default function BackpackPage() {
  const canvasRef = useRef(null);
  const [status, setStatus] = useState('loading');
  const [message, setMessage] = useState('');

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return undefined;

    RuntimeLoader.setWasmUrl('/rive.wasm');
    RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
    RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

    const rive = new Rive({
      src: RIV_URL,
      canvas,
      artboard: 'Pack',
      stateMachines: 'Pack',
      autoplay: true,
      autoBind: true,
      layout: new Layout({ fit: Fit.Contain, alignment: Alignment.Center }),
      onLoad: () => {
        rive.resizeDrawingSurfaceToCanvas();
        setStatus('ready');
      },
      onLoadError: (err) => {
        setStatus('error');
        setMessage(
          'Could not load the backpack. Rebuild it with "npm run backpack:publish". ' +
            (typeof err === 'string' ? err : '')
        );
      },
    });

    const onResize = () => rive.resizeDrawingSurfaceToCanvas();
    window.addEventListener('resize', onResize);
    return () => {
      window.removeEventListener('resize', onResize);
      rive.cleanup();
    };
  }, []);

  return (
    <main
      style={{
        position: 'fixed',
        inset: 0,
        background: '#F5EBDA',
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
        aria-label="Ranger Pack. Drag the zip pull around the backpack to open it, then hover the gear for details."
        style={{ width: '100%', height: '100%', touchAction: 'none' }}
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
          {status === 'loading' ? 'Loading Ranger Pack…' : message}
        </div>
      )}
    </main>
  );
}
