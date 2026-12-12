import React, { Suspense, lazy, useEffect, useState } from 'react';
import ShowcaseNav from './components/ShowcaseNav.jsx';

const DeskLampPage = lazy(() => import('./pages/DeskLampPage.jsx'));
const WardrobePage = lazy(() => import('./pages/WardrobePage.jsx'));
const HeadphonePage = lazy(() => import('./pages/HeadphonePage.jsx'));
const DesertRangerPage = lazy(() => import('./pages/DesertRangerPage.jsx'));
const BackpackPage = lazy(() => import('./pages/BackpackPage.jsx'));
const RacingHudPage = lazy(() => import('./pages/RacingHudPage.jsx'));
const LootChestPage = lazy(() => import('./pages/LootChestPage.jsx'));
const EnergyShieldPage = lazy(() => import('./pages/EnergyShieldPage.jsx'));
const HeroSelectPage = lazy(() => import('./pages/HeroSelectPage.jsx'));
const LanternfallPage = lazy(() => import('./pages/LanternfallPage.jsx'));
const CovePiecesPage = lazy(() => import('./pages/CovePiecesPage.jsx'));
const ArmoryPage = lazy(() => import('./pages/ArmoryPage.jsx'));
const Range7Page = lazy(() => import('./pages/Range7Page.jsx'));
const RoomDesignerPage = lazy(() => import('./pages/RoomDesignerPage.jsx'));

/*
 * Tiny dependency-free router.
 * "/"          -> Desk lamp (the original Lamplight site)
 * "/wardrobe"  -> Interactive oak wardrobe pitch
 * "/headphone" -> Aura Pro X (Interactive 3D Headphone Showcase)
 * "/desert-ranger" -> Desert Ranger (the run-and-gun game; keeps its save in localStorage)
 * "/backpack" -> Ranger Pack (drag the zip to unzip a backpack)
 * "/racing-hud"    -> Apex Racing HUD (AAA Game Telemetry & Unity HUD)
 * "/loot-chest"    -> Loot Chest & Card Reveal
 * "/energy-shield" -> Energy Shield (Blender .glb in a GPU Canvas, WGSL shader)
 * "/hero-select"   -> Hero Select (Mixamo hero in Rive, skins, magic VFX, Unity-ready)
 * "/lanternfall"   -> Lanternfall (game menu system over a live 3D lighthouse scene)
 * "/cove-pieces"   -> Cove Pieces (picture-block puzzle game; keeps its save in localStorage)
 * "/armory"        -> Armory (weapon inspect and loadout screen around a Blender rifle)
 * "/range7"        -> Range 7 (over-the-shoulder shooting range trainer; keeps its save in localStorage)
 * "/room"          -> Room Designer (isometric room builder; save in localStorage, share links, PNG export)
 */
const PAGES = {
  'desk-lamp': {
    path: '/',
    title: 'Lamplight — A Nightly Ritual for Readers',
    Component: DeskLampPage,
  },
  wardrobe: {
    path: '/wardrobe',
    title: 'A Concept Piece — Interactive Oak Wardrobe for Product Pages',
    Component: WardrobePage,
  },
  headphone: {
    path: '/headphone',
    title: 'Aura Pro X — 3D Spatial Audio & Rive Showcase',
    Component: HeadphonePage,
  },
  'desert-ranger': {
    path: '/desert-ranger',
    title: 'Desert Ranger — A Rive Run-and-Gun',
    Component: DesertRangerPage,
  },
  backpack: {
    path: '/backpack',
    title: 'Ranger Pack — An Interactive Rive Zipper',
    Component: BackpackPage,
  },
  'racing-hud': {
    path: '/racing-hud',
    title: 'Apex Racing HUD — Dynamic Game Telemetry for Unity & Web',
    Component: RacingHudPage,
  },
  'loot-chest': {
    path: '/loot-chest',
    title: 'Loot Chest & Card Reveal — Gacha VFX for Unity & Web',
    Component: LootChestPage,
  },
  'energy-shield': {
    path: '/energy-shield',
    title: 'Energy Shield — Real-time 3D from Blender in Rive',
    Component: EnergyShieldPage,
  },
  'hero-select': {
    path: '/hero-select',
    title: 'Hero Select — A 3D Character Select Screen in Rive',
    Component: HeroSelectPage,
  },
  lanternfall: {
    path: '/lanternfall',
    title: 'Lanternfall — A Game Menu System in Rive',
    Component: LanternfallPage,
  },
  'cove-pieces': {
    path: '/cove-pieces',
    title: 'Cove Pieces — A Picture Puzzle Game in Rive',
    Component: CovePiecesPage,
  },
  armory: {
    path: '/armory',
    title: 'Armory — A Weapon Inspect & Loadout Screen in Rive',
    Component: ArmoryPage,
  },
  range7: {
    path: '/range7',
    title: 'Range 7 — A 3D Shooting Range Trainer in Rive',
    Component: Range7Page,
  },
  room: {
    path: '/room',
    title: 'Room Designer — An Isometric Room Builder in Rive',
    Component: RoomDesignerPage,
  },
};

function pageFromPath(pathname) {
  const clean = pathname.replace(/\/+$/, '') || '/';
  if (clean === '/wardrobe') return 'wardrobe';
  if (clean === '/headphone') return 'headphone';
  if (clean === '/desert-ranger') return 'desert-ranger';
  if (clean === '/backpack') return 'backpack';
  if (clean === '/racing-hud') return 'racing-hud';
  if (clean === '/loot-chest') return 'loot-chest';
  if (clean === '/energy-shield') return 'energy-shield';
  if (clean === '/hero-select') return 'hero-select';
  if (clean === '/lanternfall') return 'lanternfall';
  if (clean === '/cove-pieces') return 'cove-pieces';
  if (clean === '/armory') return 'armory';
  if (clean === '/range7') return 'range7';
  if (clean === '/room') return 'room';
  return 'desk-lamp';
}

export default function App() {
  const [currentPage, setCurrentPage] = useState(() => pageFromPath(window.location.pathname));

  // Keep in sync with browser back/forward
  useEffect(() => {
    const onPopState = () => setCurrentPage(pageFromPath(window.location.pathname));
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, []);

  // Per-page document title
  useEffect(() => {
    document.title = PAGES[currentPage].title;
  }, [currentPage]);

  const navigate = (pageId) => {
    if (pageId === currentPage) return;
    window.history.pushState({}, '', PAGES[pageId].path);
    setCurrentPage(pageId);
    window.scrollTo({ top: 0, behavior: 'instant' });
  };

  const { Component } = PAGES[currentPage];

  return (
    <>
      <Suspense fallback={<div className="page-loading-skeleton" />}>
        {/* key forces a clean mount so each Rive instance is torn down between pages */}
        <Component key={currentPage} />
      </Suspense>
      {/* Spacer so the floating switcher never covers the footer */}
      <div
        className="showcase-nav-spacer"
        style={{ background: currentPage === 'desk-lamp' ? '#080C10' : 'transparent' }}
        aria-hidden="true"
      />
      <ShowcaseNav currentPage={currentPage} onNavigate={navigate} />
    </>
  );
}
