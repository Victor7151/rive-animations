import React, { useState, useEffect, useRef } from 'react';
import { Rive, Layout, Fit, Alignment, RuntimeLoader } from '@rive-app/webgl2-threads';
import {
  Sparkles,
  Layers,
  Eye,
  Sun,
  Flame,
  Radio,
  ExternalLink,
  ChevronRight,
  Maximize2,
  CheckCircle2,
  Cpu,
  Volume2,
  Shield,
  Zap,
  Rotate3d,
  Type,
  Palette,
  Lightbulb,
  Pin,
  Search,
  Crosshair,
} from 'lucide-react';

const COLORWAYS = [
  {
    id: 0,
    name: 'Midnight Graphite',
    subtitle: 'Stealth Anodized Black · Champagne Gold Yokes',
    base: '#2E3038',
    accent: '#C9A86A',
    finish: 'Soft-touch velvet matte',
  },
  {
    id: 1,
    name: 'Platinum Silver',
    subtitle: 'Raw Bead-Blasted Aluminum · Sapphire Blue Accents',
    base: '#E2E4E9',
    accent: '#4A90E2',
    finish: 'Brushed aerospace aluminum',
  },
  {
    id: 2,
    name: 'Sunset Coral',
    subtitle: 'Warm Terracotta Satin · Golden Amber Highlights',
    base: '#E05638',
    accent: '#FFB300',
    finish: 'Anodized satin sheen',
  },
];

const LIGHT_PRESETS = [
  { id: 0, label: 'Clean Studio', icon: Sun, color: '#FFFFFF' },
  { id: 1, label: 'Cyber Neon', icon: Zap, color: '#00E5FF' },
  { id: 2, label: 'Warm Sunset', icon: Flame, color: '#FFA834' },
];

const FOCUS_TARGETS = [
  { id: 0, label: 'Full Overview', short: 'Overview', icon: Maximize2, desc: 'Complete 3D perspective' },
  { id: 1, label: 'Laser Monogram', short: 'Monogram', icon: Type, desc: 'Laser-etched outer cap disc' },
  { id: 2, label: '40mm Driver', short: 'Driver', icon: Volume2, desc: 'Acoustic beryllium chamber' },
  { id: 3, label: 'CNC Slider', short: 'Slider', icon: Layers, desc: 'Stepless micrometer rail' },
];

const SPECS = [
  { label: 'Transducer', value: '40mm Custom Beryllium Diaphragm', icon: Volume2 },
  { label: 'Chamber Material', value: 'CNC-Milled Aerospace Aluminum', icon: Cpu },
  { label: 'Distortion (THD)', value: '< 0.08% @ 1kHz (Audiophile Grade)', icon: Zap },
  { label: 'Battery Reserve', value: '40 Hours Playback · USB-C Fast Charge', icon: Shield },
];

export default function HeadphonePage() {
  const [activeColorway, setActiveColorway] = useState(0);
  const [activeLight, setActiveLight] = useState(0);
  const [isExploded, setIsExploded] = useState(false);
  const [isXray, setIsXray] = useState(false);
  const [showHotspots, setShowHotspots] = useState(true);
  const [focusTarget, setFocusTarget] = useState(0);
  const [engravingText, setEngravingText] = useState('VICTOR');

  const [isLoaded, setIsLoaded] = useState(false);
  const [hasError, setHasError] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const canvasRef = useRef(null);
  const riveRef = useRef(null);

  const RIVE_URL = 'https://editor.rive.app/file/spin-a-3d-headphone-or-watch/2754983';

  // Core synchronization bridge to Rive 3D ViewModel
  const updateRiveState = (updates) => {
    try {
      const rive = riveRef.current;
      if (!rive) return;
      let vmi = rive.viewModelInstance;
      if (!vmi) {
        const vm = rive.viewModelByName('Headphone');
        if (vm) {
          vmi = vm.defaultInstance();
          rive.bindViewModelInstance(vmi);
        }
      }
      if (!vmi) {
        console.warn('[Headphone Rive] No viewModelInstance found');
        return;
      }

      if ('engraving' in updates) {
        const val = String(updates.engraving).trim().toUpperCase() || 'AURA';
        const p = vmi.string('engraving');
        if (p) p.value = val;
      }

      if ('colorway' in updates) {
        const c = Number(updates.colorway);
        const varP = vmi.number('variant');
        if (varP) varP.value = c;
        const matP = vmi.number('materialIndex');
        if (matP) matP.value = c;

        const nameP = vmi.string('colorName');
        const baseP = vmi.color('baseColor');
        const accP = vmi.color('accentColor');

        if (c === 0) {
          if (nameP) nameP.value = 'Midnight Graphite';
          if (baseP) baseP.value = 0xFF2E3038;
          if (accP) accP.value = 0xFFC9A86A;
        } else if (c === 1) {
          if (nameP) nameP.value = 'Platinum Silver';
          if (baseP) baseP.value = 0xFFE2E4E9;
          if (accP) accP.value = 0xFF4A90E2;
        } else if (c === 2) {
          if (nameP) nameP.value = 'Sunset Coral';
          if (baseP) baseP.value = 0xFFE05638;
          if (accP) accP.value = 0xFFFFB300;
        }
      }

      if ('lightPreset' in updates) {
        const p = vmi.number('lightPreset');
        if (p) p.value = Number(updates.lightPreset);
      }

      if ('exploded' in updates) {
        const p = vmi.boolean('exploded');
        if (p) p.value = Boolean(updates.exploded);
      }

      if ('xray' in updates) {
        const p = vmi.boolean('xray');
        if (p) p.value = Boolean(updates.xray);
      }

      if ('showHotspots' in updates) {
        const p = vmi.boolean('showHotspots');
        if (p) p.value = Boolean(updates.showHotspots);
      }

      if ('focusTarget' in updates) {
        const p = vmi.number('focusTarget');
        if (p) p.value = Number(updates.focusTarget);
      }

      // Reapply data bindings across the artboard & refresh canvas
      rive.bind();
      rive.startRendering();
    } catch (e) {
      console.error('[Headphone Rive] Error updating state:', e);
    }
  };

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;

    let riveInstance = null;

    try {
      RuntimeLoader.setWasmUrl('/rive.wasm');
      RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
      RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');

      riveInstance = new Rive({
        src: '/headphone.riv',
        canvas: canvas,
        artboard: 'Product Viewer',
        stateMachine: 'Viewer',
        autoplay: true,
        layout: new Layout({
          fit: Fit.Contain,
          alignment: Alignment.Center,
        }),
        onLoad: () => {
          console.log('[Headphone Rive] Loaded successfully!');
          window.__riveInstance = riveInstance;
          if (riveInstance) {
            riveInstance.resizeDrawingSurfaceToCanvas();
            const vm = riveInstance.viewModelByName('Headphone');
            if (vm) {
              const vmi = vm.defaultInstance();
              riveInstance.bindViewModelInstance(vmi);
            }
            // Sync initial state once loaded
            updateRiveState({
              engraving: engravingText,
              colorway: activeColorway,
              lightPreset: activeLight,
              exploded: isExploded,
              xray: isXray,
              showHotspots: showHotspots,
            });
          }
          setIsLoaded(true);
          setHasError(false);
        },
        onLoadError: (err) => {
          console.error('[Headphone Rive] Load error:', err);
          setHasError(true);
          setErrorMessage(typeof err === 'string' ? err : 'Failed to initialize Rive 3D runtime.');
        },
      });

      riveRef.current = riveInstance;

      const handleResize = () => {
        if (riveInstance) {
          riveInstance.resizeDrawingSurfaceToCanvas();
        }
      };

      window.addEventListener('resize', handleResize);

      return () => {
        window.removeEventListener('resize', handleResize);
        if (riveInstance) {
          riveInstance.cleanup();
        }
      };
    } catch (err) {
      console.error('[Headphone Rive] Init exception:', err);
      setHasError(true);
      setErrorMessage(err?.message || 'Error creating Rive instance');
    }
  }, []);

  const handleColorChange = (id) => {
    setActiveColorway(id);
    updateRiveState({ colorway: id });
  };

  const handleLightChange = (id) => {
    setActiveLight(id);
    updateRiveState({ lightPreset: id });
  };

  const handleToggleExploded = () => {
    const next = !isExploded;
    setIsExploded(next);
    if (next && isXray) setIsXray(false);
    updateRiveState({ exploded: next, xray: false });
  };

  const handleToggleXray = () => {
    const next = !isXray;
    setIsXray(next);
    if (next && isExploded) setIsExploded(false);
    updateRiveState({ xray: next, exploded: false });
  };

  const handleToggleHotspots = () => {
    const next = !showHotspots;
    setShowHotspots(next);
    updateRiveState({ showHotspots: next });
  };

  const handleFocusChange = (targetId) => {
    setFocusTarget(targetId);
    updateRiveState({ focusTarget: targetId });
  };

  const handleEngravingChange = (text, zoomIn = false) => {
    setEngravingText(text);
    if (zoomIn && focusTarget !== 1) {
      setFocusTarget(1);
      updateRiveState({ engraving: text, focusTarget: 1 });
    } else {
      updateRiveState({ engraving: text });
    }
  };

  const selectedColor = COLORWAYS[activeColorway];

  return (
    <div className="headphone-page" style={{ background: '#090A0E', color: '#F1F2F5', minHeight: '100vh', fontFamily: 'system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif' }}>
      
      {/* Background radial atmosphere */}
      <div
        style={{
          position: 'fixed',
          top: 0,
          left: 0,
          right: 0,
          height: '600px',
          background: 'radial-gradient(circle at 50% 15%, rgba(201, 168, 106, 0.12) 0%, rgba(13, 14, 18, 0) 70%)',
          pointerEvents: 'none',
          zIndex: 0,
        }}
        aria-hidden="true"
      />

      <div style={{ position: 'relative', zIndex: 1, maxWidth: '1240px', margin: '0 auto', padding: '60px 24px 140px' }}>
        
        {/* Header Eyebrow & Badges */}
        <div style={{ textAlign: 'center', marginBottom: '24px' }}>
          <div
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: '8px',
              padding: '6px 14px',
              borderRadius: '999px',
              background: 'rgba(201, 168, 106, 0.12)',
              border: '1px solid rgba(201, 168, 106, 0.35)',
              color: '#C9A86A',
              fontSize: '12px',
              fontWeight: 600,
              letterSpacing: '1.2px',
              textTransform: 'uppercase',
            }}
          >
            <Sparkles size={14} />
            AURA AUDIO · RIVE 3D SHOWCASE
          </div>
        </div>

        {/* Hero Title */}
        <div style={{ textAlign: 'center', maxWidth: '820px', margin: '0 auto 40px' }}>
          <h1
            style={{
              fontSize: 'clamp(36px, 6vw, 64px)',
              fontWeight: 700,
              lineHeight: 1.1,
              letterSpacing: '-1.5px',
              margin: '0 0 16px',
              background: 'linear-gradient(180deg, #FFFFFF 0%, #A4A9B8 100%)',
              WebkitBackgroundClip: 'text',
              WebkitTextFillColor: 'transparent',
            }}
          >
            Aura Pro X
          </h1>
          <p
            style={{
              fontSize: 'clamp(16px, 2vw, 20px)',
              color: '#8E94A4',
              lineHeight: 1.6,
              margin: 0,
            }}
          >
            Sculpted in sound. Tailored in aluminum. An interactive 3D flagship headphone built directly in Rive with real-time PBR matcaps, 3D laser engraving, kinematic exploded views, and holographic X-Ray acoustics.
          </p>
        </div>

        {/* Interactive Viewer Showcase Stage */}
        <div
          style={{
            background: '#12141A',
            borderRadius: '24px',
            border: '1px solid rgba(255, 255, 255, 0.08)',
            boxShadow: '0 30px 80px -20px rgba(0,0,0,0.8), 0 0 60px -20px rgba(201, 168, 106, 0.15)',
            overflow: 'hidden',
            marginBottom: '32px',
          }}
        >
          {/* Top Bar */}
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              padding: '16px 24px',
              borderBottom: '1px solid rgba(255, 255, 255, 0.06)',
              background: 'rgba(18, 20, 26, 0.9)',
              backdropFilter: 'blur(10px)',
              flexWrap: 'wrap',
              gap: '12px',
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
              <span
                style={{
                  width: '10px',
                  height: '10px',
                  borderRadius: '50%',
                  background: selectedColor.accent,
                  boxShadow: `0 0 10px ${selectedColor.accent}`,
                  display: 'inline-block',
                }}
              />
              <span style={{ fontSize: '13px', fontWeight: 600, color: '#FFFFFF', letterSpacing: '0.5px' }}>
                ACTIVE COLORWAY: {selectedColor.name.toUpperCase()}
              </span>
            </div>

            {/* Camera Focus & Zoom Quick Switcher */}
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: '4px',
                background: 'rgba(0, 0, 0, 0.45)',
                padding: '4px 6px',
                borderRadius: '10px',
                border: '1px solid rgba(255, 255, 255, 0.08)',
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: '4px', marginRight: '4px', color: '#8E94A4', fontSize: '11px', fontWeight: 600 }}>
                <Crosshair size={13} color="#C9A86A" />
                <span style={{ display: 'none', md: 'inline' }}>CAMERA:</span>
              </div>
              {FOCUS_TARGETS.map((t) => {
                const isTarget = focusTarget === t.id;
                const Icon = t.icon;
                return (
                  <button
                    key={t.id}
                    onClick={() => handleFocusChange(t.id)}
                    title={t.desc}
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: '5px',
                      padding: '5px 10px',
                      borderRadius: '7px',
                      background: isTarget ? '#C9A86A' : 'transparent',
                      color: isTarget ? '#0D0E12' : '#8E94A4',
                      border: 'none',
                      fontSize: '11px',
                      fontWeight: 700,
                      cursor: 'pointer',
                      transition: 'all 0.15s',
                    }}
                  >
                    <Icon size={12} />
                    <span>{t.short}</span>
                  </button>
                );
              })}
            </div>

            <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
              <a
                href={RIVE_URL}
                target="_blank"
                rel="noopener noreferrer"
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: '6px',
                  padding: '7px 14px',
                  borderRadius: '8px',
                  background: 'rgba(255, 255, 255, 0.06)',
                  border: '1px solid rgba(255, 255, 255, 0.12)',
                  color: '#FFFFFF',
                  fontSize: '12px',
                  fontWeight: 600,
                  textDecoration: 'none',
                  transition: 'all 0.2s',
                }}
              >
                <span>Open in Rive Editor</span>
                <ExternalLink size={13} />
              </a>
            </div>
          </div>

          {/* Main Visual Display */}
          <div
            style={{
              position: 'relative',
              width: '100%',
              aspectRatio: '1200 / 720',
              background: '#0D0E12',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              overflow: 'hidden',
            }}
          >
            {/* Loading / Fallback Image Overlay */}
            {!isLoaded && (
              <div
                style={{
                  position: 'absolute',
                  inset: 0,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  background: '#0D0E12',
                  zIndex: 2,
                }}
              >
                <div
                  style={{
                    padding: '12px 24px',
                    borderRadius: '12px',
                    background: 'rgba(15, 17, 23, 0.9)',
                    border: '1px solid rgba(201, 168, 106, 0.3)',
                    color: '#C9A86A',
                    fontSize: '13px',
                    fontWeight: 600,
                    display: 'flex',
                    alignItems: 'center',
                    gap: '10px',
                    boxShadow: '0 8px 32px rgba(0,0,0,0.6)',
                  }}
                >
                  <Rotate3d size={16} className="animate-spin" />
                  <span>Loading Rive 3D Engine & Mesh…</span>
                </div>
              </div>
            )}

            {/* Interactive Rive Canvas */}
            <canvas
              ref={canvasRef}
              width={2400}
              height={1440}
              style={{
                width: '100%',
                height: '100%',
                display: 'block',
                cursor: 'grab',
                touchAction: 'none',
              }}
            />

            {/* Active Camera Target & Zoom Pill */}
            {focusTarget > 0 && (
              <div
                style={{
                  position: 'absolute',
                  top: '20px',
                  left: '24px',
                  background: 'rgba(15, 17, 23, 0.92)',
                  backdropFilter: 'blur(12px)',
                  padding: '8px 14px',
                  borderRadius: '10px',
                  border: '1px solid rgba(201, 168, 106, 0.5)',
                  display: 'flex',
                  alignItems: 'center',
                  gap: '12px',
                  fontSize: '12px',
                  color: '#FFFFFF',
                  zIndex: 3,
                  boxShadow: '0 8px 30px rgba(0,0,0,0.6)',
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: '6px' }}>
                  <Crosshair size={14} color="#C9A86A" />
                  <span>
                    <strong>ZOOM LOCKED:</strong> {FOCUS_TARGETS[focusTarget].label.toUpperCase()} (2.5×)
                  </span>
                </div>
                <button
                  onClick={() => handleFocusChange(0)}
                  style={{
                    background: 'rgba(255, 255, 255, 0.1)',
                    border: '1px solid rgba(255, 255, 255, 0.2)',
                    color: '#C9A86A',
                    padding: '3px 10px',
                    borderRadius: '6px',
                    fontSize: '11px',
                    fontWeight: 700,
                    cursor: 'pointer',
                    transition: 'all 0.15s',
                  }}
                >
                  Reset View
                </button>
              </div>
            )}

            {/* Floating Interaction Hint Overlay */}
            <div
              style={{
                position: 'absolute',
                bottom: '20px',
                left: '24px',
                background: 'rgba(15, 17, 23, 0.85)',
                backdropFilter: 'blur(12px)',
                padding: '8px 16px',
                borderRadius: '8px',
                border: '1px solid rgba(255, 255, 255, 0.1)',
                display: 'flex',
                alignItems: 'center',
                gap: '8px',
                fontSize: '12px',
                color: '#B0B5C4',
                pointerEvents: 'none',
                zIndex: 3,
              }}
            >
              <Rotate3d size={13} color="#C9A86A" />
              <span>Click & Drag to Orbit 3D · Interactive Physics & Momentum</span>
            </div>
          </div>

          {/* Interactive Web Controls Panel */}
          <div
            style={{
              padding: '24px 28px',
              background: '#101218',
              borderTop: '1px solid rgba(255, 255, 255, 0.08)',
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fit, minmax(260px, 1fr))',
              gap: '24px',
            }}
          >
            {/* Control 1: Live Laser Engraving Customizer */}
            <div style={{ background: '#161822', padding: '18px 20px', borderRadius: '14px', border: '1px solid rgba(255, 255, 255, 0.06)' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: '#C9A86A', fontSize: '12px', fontWeight: 700, textTransform: 'uppercase', letterSpacing: '0.8px', marginBottom: '10px' }}>
                <Type size={15} />
                <span>Custom 3D Laser Engraving</span>
              </div>
              <div style={{ position: 'relative', marginBottom: '10px' }}>
                <input
                  type="text"
                  maxLength={10}
                  value={engravingText}
                  onFocus={() => handleFocusChange(1)}
                  onChange={(e) => handleEngravingChange(e.target.value, true)}
                  placeholder="Type name (e.g. VICTOR)..."
                  style={{
                    width: '100%',
                    boxSizing: 'border-box',
                    padding: '10px 14px',
                    borderRadius: '8px',
                    background: '#0D0E14',
                    border: focusTarget === 1 ? '1px solid #C9A86A' : '1px solid rgba(201, 168, 106, 0.35)',
                    boxShadow: focusTarget === 1 ? '0 0 12px rgba(201, 168, 106, 0.2)' : 'none',
                    color: '#FFFFFF',
                    fontSize: '14px',
                    fontWeight: 600,
                    letterSpacing: '1px',
                    outline: 'none',
                    transition: 'all 0.2s',
                  }}
                />
              </div>
              {/* Monogram Preset Chips */}
              <div style={{ display: 'flex', gap: '6px', flexWrap: 'wrap' }}>
                {['VICTOR', 'AURA PRO', 'STUDIO 01', 'ALEX', 'JOHNNY'].map((preset) => (
                  <button
                    key={preset}
                    onClick={() => handleEngravingChange(preset, true)}
                    style={{
                      padding: '4px 10px',
                      borderRadius: '6px',
                      border: engravingText === preset ? '1px solid #C9A86A' : '1px solid rgba(255, 255, 255, 0.1)',
                      background: engravingText === preset ? 'rgba(201, 168, 106, 0.2)' : 'rgba(255, 255, 255, 0.04)',
                      color: engravingText === preset ? '#C9A86A' : '#8E94A4',
                      fontSize: '11px',
                      fontWeight: 600,
                      cursor: 'pointer',
                      transition: 'all 0.15s',
                    }}
                  >
                    {preset}
                  </button>
                ))}
              </div>
            </div>

            {/* Control 2: Colorway Selector */}
            <div style={{ background: '#161822', padding: '18px 20px', borderRadius: '14px', border: '1px solid rgba(255, 255, 255, 0.06)' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: '#C9A86A', fontSize: '12px', fontWeight: 700, textTransform: 'uppercase', letterSpacing: '0.8px', marginBottom: '12px' }}>
                <Palette size={15} />
                <span>Colourway Finishes</span>
              </div>
              <div style={{ display: 'flex', gap: '12px' }}>
                {COLORWAYS.map((c) => {
                  const isSelected = activeColorway === c.id;
                  return (
                    <button
                      key={c.id}
                      onClick={() => handleColorChange(c.id)}
                      style={{
                        flex: 1,
                        padding: '10px 8px',
                        borderRadius: '10px',
                        border: isSelected ? `2px solid ${c.accent}` : '1px solid rgba(255, 255, 255, 0.08)',
                        background: isSelected ? 'rgba(255, 255, 255, 0.08)' : 'rgba(0, 0, 0, 0.2)',
                        cursor: 'pointer',
                        textAlign: 'center',
                        transition: 'all 0.2s',
                        outline: 'none',
                      }}
                    >
                      <div
                        style={{
                          width: '26px',
                          height: '26px',
                          borderRadius: '50%',
                          background: c.base,
                          border: `3px solid ${c.accent}`,
                          margin: '0 auto 6px',
                          boxShadow: isSelected ? `0 0 12px ${c.accent}80` : 'none',
                        }}
                      />
                      <div style={{ fontSize: '11px', fontWeight: 600, color: isSelected ? '#FFFFFF' : '#8E94A4' }}>
                        {c.name.split(' ')[1]}
                      </div>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Control 3: Lighting Environment Rig */}
            <div style={{ background: '#161822', padding: '18px 20px', borderRadius: '14px', border: '1px solid rgba(255, 255, 255, 0.06)' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: '#C9A86A', fontSize: '12px', fontWeight: 700, textTransform: 'uppercase', letterSpacing: '0.8px', marginBottom: '12px' }}>
                <Lightbulb size={15} />
                <span>Studio Lighting Presets</span>
              </div>
              <div style={{ display: 'flex', gap: '8px' }}>
                {LIGHT_PRESETS.map((preset) => {
                  const isSelected = activeLight === preset.id;
                  const Icon = preset.icon;
                  return (
                    <button
                      key={preset.id}
                      onClick={() => handleLightChange(preset.id)}
                      style={{
                        flex: 1,
                        padding: '10px 6px',
                        borderRadius: '8px',
                        border: isSelected ? `1px solid ${preset.color}` : '1px solid rgba(255, 255, 255, 0.08)',
                        background: isSelected ? `${preset.color}20` : 'rgba(0, 0, 0, 0.2)',
                        color: isSelected ? preset.color : '#8E94A4',
                        cursor: 'pointer',
                        display: 'flex',
                        flexDirection: 'column',
                        alignItems: 'center',
                        gap: '6px',
                        transition: 'all 0.2s',
                        outline: 'none',
                      }}
                    >
                      <Icon size={16} />
                      <span style={{ fontSize: '11px', fontWeight: 600 }}>{preset.label.split(' ')[0]}</span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Control 4: Mechanical & Acoustic View Toggles */}
            <div style={{ background: '#161822', padding: '18px 20px', borderRadius: '14px', border: '1px solid rgba(255, 255, 255, 0.06)' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: '#C9A86A', fontSize: '12px', fontWeight: 700, textTransform: 'uppercase', letterSpacing: '0.8px', marginBottom: '12px' }}>
                <Layers size={15} />
                <span>Mechanical & Blueprint Modes</span>
              </div>
              <div style={{ display: 'flex', gap: '8px' }}>
                <button
                  onClick={handleToggleExploded}
                  style={{
                    flex: 1,
                    padding: '10px 8px',
                    borderRadius: '8px',
                    border: isExploded ? '1px solid #C9A86A' : '1px solid rgba(255, 255, 255, 0.08)',
                    background: isExploded ? 'rgba(201, 168, 106, 0.2)' : 'rgba(0, 0, 0, 0.2)',
                    color: isExploded ? '#C9A86A' : '#8E94A4',
                    fontSize: '11px',
                    fontWeight: 600,
                    cursor: 'pointer',
                    transition: 'all 0.2s',
                  }}
                >
                  Exploded 3D
                </button>
                <button
                  onClick={handleToggleXray}
                  style={{
                    flex: 1,
                    padding: '10px 8px',
                    borderRadius: '8px',
                    border: isXray ? '1px solid #00E5FF' : '1px solid rgba(255, 255, 255, 0.08)',
                    background: isXray ? 'rgba(0, 229, 255, 0.2)' : 'rgba(0, 0, 0, 0.2)',
                    color: isXray ? '#00E5FF' : '#8E94A4',
                    fontSize: '11px',
                    fontWeight: 600,
                    cursor: 'pointer',
                    transition: 'all 0.2s',
                  }}
                >
                  X-Ray Blueprint
                </button>
                <button
                  onClick={handleToggleHotspots}
                  style={{
                    flex: 1,
                    padding: '10px 8px',
                    borderRadius: '8px',
                    border: showHotspots ? '1px solid #4A90E2' : '1px solid rgba(255, 255, 255, 0.08)',
                    background: showHotspots ? 'rgba(74, 144, 226, 0.2)' : 'rgba(0, 0, 0, 0.2)',
                    color: showHotspots ? '#4A90E2' : '#8E94A4',
                    fontSize: '11px',
                    fontWeight: 600,
                    cursor: 'pointer',
                    transition: 'all 0.2s',
                  }}
                >
                  3D Pins
                </button>
              </div>
            </div>

            {/* Control 5: 3D Camera Target & Macro Zoom */}
            <div style={{ background: '#161822', padding: '18px 20px', borderRadius: '14px', border: '1px solid rgba(255, 255, 255, 0.06)' }}>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: '12px' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: '#C9A86A', fontSize: '12px', fontWeight: 700, textTransform: 'uppercase', letterSpacing: '0.8px' }}>
                  <Crosshair size={15} />
                  <span>3D Camera Macro Zoom</span>
                </div>
                {focusTarget > 0 && (
                  <button
                    onClick={() => handleFocusChange(0)}
                    style={{
                      background: 'transparent',
                      border: 'none',
                      color: '#C9A86A',
                      fontSize: '11px',
                      fontWeight: 600,
                      cursor: 'pointer',
                      textDecoration: 'underline',
                    }}
                  >
                    Reset Zoom
                  </button>
                )}
              </div>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, 1fr)', gap: '8px' }}>
                {FOCUS_TARGETS.map((t) => {
                  const isTarget = focusTarget === t.id;
                  const Icon = t.icon;
                  return (
                    <button
                      key={t.id}
                      onClick={() => handleFocusChange(t.id)}
                      style={{
                        padding: '9px 10px',
                        borderRadius: '8px',
                        border: isTarget ? '1px solid #C9A86A' : '1px solid rgba(255, 255, 255, 0.08)',
                        background: isTarget ? 'rgba(201, 168, 106, 0.18)' : 'rgba(0, 0, 0, 0.25)',
                        color: isTarget ? '#C9A86A' : '#8E94A4',
                        cursor: 'pointer',
                        display: 'flex',
                        alignItems: 'center',
                        gap: '7px',
                        fontSize: '11px',
                        fontWeight: 600,
                        transition: 'all 0.15s',
                        textAlign: 'left',
                      }}
                    >
                      <Icon size={14} />
                      <span style={{ color: isTarget ? '#FFFFFF' : '#8E94A4' }}>{t.label}</span>
                    </button>
                  );
                })}
              </div>
            </div>

          </div>
        </div>

        {/* Feature Grid: 4 Pillars of Excellence */}
        <div
          style={{
            display: 'grid',
            gridTemplateColumns: 'repeat(auto-fit, minmax(280px, 1fr))',
            gap: '24px',
            marginBottom: '48px',
          }}
        >
          <div
            style={{
              background: '#12141A',
              padding: '28px',
              borderRadius: '16px',
              border: '1px solid rgba(255, 255, 255, 0.06)',
            }}
          >
            <div style={{ color: '#C9A86A', marginBottom: '16px' }}>
              <Layers size={28} />
            </div>
            <h3 style={{ fontSize: '18px', fontWeight: 600, color: '#FFFFFF', margin: '0 0 10px' }}>
              Kinematic Exploded 3D
            </h3>
            <p style={{ fontSize: '14px', color: '#8E94A4', lineHeight: 1.6, margin: 0 }}>
              24 individual structural draw units smoothly separate outward along their mechanical axes. The laser-etched aluminum center disc moves in perfect perspective synchronization.
            </p>
          </div>

          <div
            style={{
              background: '#12141A',
              padding: '28px',
              borderRadius: '16px',
              border: '1px solid rgba(255, 255, 255, 0.06)',
            }}
          >
            <div style={{ color: '#00E5FF', marginBottom: '16px' }}>
              <Eye size={28} />
            </div>
            <h3 style={{ fontSize: '18px', fontWeight: 600, color: '#FFFFFF', margin: '0 0 10px' }}>
              Holographic X-Ray View
            </h3>
            <p style={{ fontSize: '14px', color: '#8E94A4', lineHeight: 1.6, margin: 0 }}>
              Outer cups fade into translucent frosted glass, unveiling glowing cyan vector contours for the internal 40mm beryllium diaphragm, neodymium magnet ring, and acoustic voice coil.
            </p>
          </div>

          <div
            style={{
              background: '#12141A',
              padding: '28px',
              borderRadius: '16px',
              border: '1px solid rgba(255, 255, 255, 0.06)',
            }}
          >
            <div style={{ color: '#FFA834', marginBottom: '16px' }}>
              <Sun size={28} />
            </div>
            <h3 style={{ fontSize: '18px', fontWeight: 600, color: '#FFFFFF', margin: '0 0 10px' }}>
              Studio Lighting Rig
            </h3>
            <p style={{ fontSize: '14px', color: '#8E94A4', lineHeight: 1.6, margin: 0 }}>
              Dynamic lighting environments rebake 96x96 PBR matcaps with custom key, fill, and rim color temperatures: Clean Studio, Cyber Neon, and Golden Sunset.
            </p>
          </div>

          <div
            style={{
              background: '#12141A',
              padding: '28px',
              borderRadius: '16px',
              border: '1px solid rgba(255, 255, 255, 0.06)',
            }}
          >
            <div style={{ color: '#FFFFFF', marginBottom: '16px' }}>
              <Sparkles size={28} />
            </div>
            <h3 style={{ fontSize: '18px', fontWeight: 600, color: '#FFFFFF', margin: '0 0 10px' }}>
              3D Laser Monogram
            </h3>
            <p style={{ fontSize: '14px', color: '#8E94A4', lineHeight: 1.6, margin: 0 }}>
              Custom laser engraving etched into the center aluminum disc. Projected with exact 3D camera affine transforms, dual-pass groove depth shadows, and backface culling.
            </p>
          </div>
        </div>

        {/* Technical Engineering Specifications */}
        <div
          style={{
            background: '#12141A',
            borderRadius: '20px',
            border: '1px solid rgba(255, 255, 255, 0.06)',
            padding: '36px',
            marginBottom: '48px',
          }}
        >
          <div style={{ textAlign: 'center', marginBottom: '32px' }}>
            <span style={{ fontSize: '11px', fontWeight: 600, color: '#C9A86A', letterSpacing: '1.4px', textTransform: 'uppercase' }}>
              ACOUSTIC ENGINEERING
            </span>
            <h2 style={{ fontSize: '28px', fontWeight: 700, color: '#FFFFFF', margin: '8px 0 0' }}>
              Hardware Specifications
            </h2>
          </div>

          <div
            style={{
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fit, minmax(240px, 1fr))',
              gap: '24px',
            }}
          >
            {SPECS.map((spec, i) => {
              const Icon = spec.icon;
              return (
                <div
                  key={i}
                  style={{
                    display: 'flex',
                    alignItems: 'flex-start',
                    gap: '14px',
                    padding: '18px',
                    borderRadius: '12px',
                    background: 'rgba(255, 255, 255, 0.02)',
                    border: '1px solid rgba(255, 255, 255, 0.04)',
                  }}
                >
                  <div style={{ color: '#C9A86A', marginTop: '2px' }}>
                    <Icon size={20} />
                  </div>
                  <div>
                    <div style={{ fontSize: '11px', color: '#7E8494', textTransform: 'uppercase', letterSpacing: '0.6px', marginBottom: '4px' }}>
                      {spec.label}
                    </div>
                    <div style={{ fontSize: '14px', fontWeight: 600, color: '#F1F2F5' }}>
                      {spec.value}
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* Live Interactive Terminal Callout */}
        <div
          style={{
            background: 'linear-gradient(145deg, #161822 0%, #101218 100%)',
            borderRadius: '20px',
            border: '1px solid rgba(201, 168, 106, 0.25)',
            padding: '40px',
            textAlign: 'center',
            boxShadow: '0 20px 50px -15px rgba(0, 0, 0, 0.5)',
          }}
        >
          <div style={{ display: 'inline-flex', padding: '12px', borderRadius: '16px', background: 'rgba(201, 168, 106, 0.1)', color: '#C9A86A', marginBottom: '16px' }}>
            <Maximize2 size={32} />
          </div>
          <h2 style={{ fontSize: '28px', fontWeight: 700, color: '#FFFFFF', margin: '0 0 12px' }}>
            Experience in 60 FPS Native 3D
          </h2>
          <p style={{ fontSize: '15px', color: '#9DA2B2', maxWidth: '640px', margin: '0 auto 24px', lineHeight: 1.6 }}>
            Run the interactive 3D viewer directly on your machine or inspect the live remote revision in your Rive workspace.
          </p>

          <div style={{ display: 'inline-flex', flexWrap: 'wrap', gap: '14px', justifyContent: 'center' }}>
            <div
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: '10px',
                background: '#090A0D',
                padding: '12px 20px',
                borderRadius: '10px',
                border: '1px solid rgba(255, 255, 255, 0.1)',
                fontFamily: 'monospace',
                fontSize: '13px',
                color: '#C9A86A',
              }}
            >
              <span>$ rive "Spin a 3d headphone or watch"</span>
            </div>

            <a
              href={RIVE_URL}
              target="_blank"
              rel="noopener noreferrer"
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: '8px',
                padding: '12px 24px',
                borderRadius: '10px',
                background: 'linear-gradient(135deg, #D4AF37 0%, #AA8220 100%)',
                color: '#0D0E12',
                fontWeight: 700,
                fontSize: '13px',
                textDecoration: 'none',
                boxShadow: '0 8px 20px rgba(212, 175, 55, 0.25)',
              }}
            >
              <span>Open in Rive Workspace</span>
              <ExternalLink size={14} />
            </a>
          </div>
        </div>

      </div>
    </div>
  );
}
