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
} from 'lucide-react';

const PREVIEW_MODES = [
  {
    id: 'hotspots',
    label: '3D Hotspots',
    image: '/headphone/hotspots.png',
    badge: 'Interactive Perspective Pins',
    description: '3D indicator pins tracked across camera rotation with leader lines and engineering badges.',
    accent: '#C9A86A',
  },
  {
    id: 'exploded',
    label: 'Exploded 3D',
    image: '/headphone/exploded.png',
    badge: 'Kinematic Separation',
    description: 'Separates 24 structural assemblies along geometric axes with synchronized monogram tracking.',
    accent: '#C9A86A',
  },
  {
    id: 'xray',
    label: 'X-Ray Anatomy',
    image: '/headphone/xray.png',
    badge: 'Holographic Blueprint',
    description: 'Translucent frosted shell revealing the 40mm beryllium driver, copper coils, and neodymium magnets.',
    accent: '#00E5FF',
  },
  {
    id: 'cyber',
    label: 'Cyber Neon',
    image: '/headphone/cyber.png',
    badge: 'Studio Environment',
    description: 'Vibrant electric cyan key lighting combined with vivid magenta rim speculars and navy shadows.',
    accent: '#00E5FF',
  },
  {
    id: 'sunset',
    label: 'Warm Sunset',
    image: '/headphone/sunset.png',
    badge: 'Golden Hour Lighting',
    description: 'Rich amber key illumination with champagne rose edge sheen and chocolate bronze undertones.',
    accent: '#FFA834',
  },
  {
    id: 'studio',
    label: 'Clean Studio',
    image: '/headphone/studio.png',
    badge: 'Apple-Style High-Key',
    description: 'Ultra-crisp softbox studio reflections with balanced fill light and dual-layer micro-grain.',
    accent: '#FFFFFF',
  },
];

const SPECS = [
  { label: 'Transducer', value: '40mm Custom Beryllium Diaphragm', icon: Volume2 },
  { label: 'Chamber Material', value: 'CNC-Milled Aerospace Aluminum', icon: Cpu },
  { label: 'Distortion (THD)', value: '< 0.08% @ 1kHz (Audiophile Grade)', icon: Zap },
  { label: 'Battery Reserve', value: '40 Hours Playback · USB-C Fast Charge', icon: Shield },
];

export default function HeadphonePage() {
  const [activeMode, setActiveMode] = useState(PREVIEW_MODES[0]);
  const [activeEngraving, setActiveEngraving] = useState('VICTOR');
  const [isLoaded, setIsLoaded] = useState(false);
  const [hasError, setHasError] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const canvasRef = useRef(null);
  const riveRef = useRef(null);

  const handleSelectMode = (mode) => {
    setActiveMode(mode);
    try {
      const vmi = riveRef.current?.viewModelInstance;
      if (vmi) {
        if (mode.id === 'hotspots') {
          vmi.showHotspots = true;
          vmi.exploded = false;
          vmi.xray = false;
        } else if (mode.id === 'exploded') {
          vmi.exploded = true;
          vmi.xray = false;
        } else if (mode.id === 'xray') {
          vmi.xray = true;
          vmi.exploded = false;
        } else if (mode.id === 'cyber') {
          vmi.lightPreset = 1;
        } else if (mode.id === 'sunset') {
          vmi.lightPreset = 2;
        } else if (mode.id === 'studio') {
          vmi.lightPreset = 0;
        }
      }
    } catch (err) {
      console.warn('[Headphone Rive] Error setting mode on viewModelInstance:', err);
    }
  };

  const RIVE_URL = 'https://editor.rive.app/file/spin-a-3d-headphone-or-watch/2754983';

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;

    let riveInstance = null;

    try {
      RuntimeLoader.setWasmUrl('/rive.wasm');
      RuntimeLoader.setWasmFallbackUrl('/rive_fallback.wasm');
      RuntimeLoader.setWasmThreadsUrl('/rive_threads.wasm');
      console.log('[Headphone Rive] RuntimeLoader refusal reason:', RuntimeLoader.threadsRefusal);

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
          if (riveInstance) {
            riveInstance.resizeDrawingSurfaceToCanvas();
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
            marginBottom: '40px',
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
                  background: activeMode.accent,
                  boxShadow: `0 0 10px ${activeMode.accent}`,
                  display: 'inline-block',
                }}
              />
              <span style={{ fontSize: '13px', fontWeight: 600, color: '#FFFFFF', letterSpacing: '0.5px' }}>
                ACTIVE VIEW: {activeMode.badge.toUpperCase()}
              </span>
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
                <img
                  src={activeMode.image}
                  alt={`Aura Pro X - ${activeMode.label}`}
                  style={{
                    width: '100%',
                    height: '100%',
                    objectFit: 'contain',
                    opacity: 0.6,
                    filter: 'blur(2px)',
                  }}
                />
                <div
                  style={{
                    position: 'absolute',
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
              <span>Click & Drag to Orbit 3D · Click Swatches & Presets inside Canvas</span>
            </div>
          </div>

          {/* Mode Switcher Buttons */}
          <div
            style={{
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fit, minmax(170px, 1fr))',
              gap: '1px',
              background: 'rgba(255, 255, 255, 0.06)',
              borderTop: '1px solid rgba(255, 255, 255, 0.06)',
            }}
          >
            {PREVIEW_MODES.map((mode) => {
              const isSelected = activeMode.id === mode.id;
              return (
                <button
                  key={mode.id}
                  onClick={() => handleSelectMode(mode)}
                  style={{
                    background: isSelected ? 'rgba(255, 255, 255, 0.08)' : '#12141A',
                    border: 'none',
                    padding: '16px 14px',
                    textAlign: 'left',
                    cursor: 'pointer',
                    position: 'relative',
                    transition: 'background 0.2s',
                    outline: 'none',
                  }}
                >
                  {isSelected && (
                    <div
                      style={{
                        position: 'absolute',
                        top: 0,
                        left: 0,
                        right: 0,
                        height: '3px',
                        background: mode.accent,
                      }}
                    />
                  )}
                  <div
                    style={{
                      fontSize: '11px',
                      fontWeight: 600,
                      color: isSelected ? mode.accent : '#6F7483',
                      letterSpacing: '0.8px',
                      textTransform: 'uppercase',
                      marginBottom: '4px',
                    }}
                  >
                    {mode.badge}
                  </div>
                  <div
                    style={{
                      fontSize: '14px',
                      fontWeight: 600,
                      color: isSelected ? '#FFFFFF' : '#A0A5B4',
                    }}
                  >
                    {mode.label}
                  </div>
                </button>
              );
            })}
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
