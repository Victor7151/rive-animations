import React from 'react';

export default function ShowcaseNav({ currentPage, onNavigate }) {
  const routes = [
    {
      id: 'desk-lamp',
      path: '/',
      title: 'Desk Lamp',
      badge: 'Lamplight',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M9 18h6" />
          <path d="M10 22h4" />
          <path d="M15.09 14c.18-.98.65-1.74 1.41-2.5A4.65 4.65 0 0 0 18 8 6 6 0 0 0 6 8c0 1 .23 2.23 1.5 3.5A4.61 4.61 0 0 1 8.91 14" />
        </svg>
      ),
    },
    {
      id: 'wardrobe',
      path: '/wardrobe',
      title: 'Oak Wardrobe',
      badge: 'Concept Pitch',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <rect width="18" height="18" x="3" y="3" rx="2" />
          <path d="M12 3v18" />
          <path d="M9 10v4" />
          <path d="M15 10v4" />
        </svg>
      ),
    },
    {
      id: 'headphone',
      path: '/headphone',
      title: 'Aura Pro X',
      badge: '3D Headphone',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M3 14h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a9 9 0 0 1 18 0v7a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3" />
        </svg>
      ),
    },
    {
      id: 'desert-ranger',
      path: '/desert-ranger',
      title: 'Desert Ranger',
      badge: 'Game',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M2 20h20" />
          <path d="M5 20l5-9 3 5 2-3 4 7" />
          <circle cx="17" cy="6" r="2" />
        </svg>
      ),
    },
    {
      id: 'backpack',
      path: '/backpack',
      title: 'Ranger Pack',
      badge: 'Zipper',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M4 10a4 4 0 0 1 4-4h8a4 4 0 0 1 4 4v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z" />
          <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2" />
          <path d="M8 21v-5a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v5" />
        </svg>
      ),
    },
    {
      id: 'room',
      path: '/room',
      title: 'Room Designer',
      badge: 'Builder',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M12 2l9 5v10l-9 5-9-5V7Z" />
          <path d="M12 12l9-5" />
          <path d="M12 12L3 7" />
          <path d="M12 12v10" />
        </svg>
      ),
    },
    {
      id: 'racing-hud',
      path: '/racing-hud',
      title: 'Racing HUD',
      badge: 'Unity HUD',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M12 14l4-4" />
          <path d="M3.34 19a10 10 0 1 1 17.32 0" />
        </svg>
      ),
    },
    {
      id: 'loot-chest',
      path: '/loot-chest',
      title: 'Loot Chest',
      badge: 'Gacha VFX',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <rect x="3" y="8" width="18" height="4" rx="1" />
          <path d="M12 8v13" />
          <path d="M19 12v7a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-7" />
          <path d="M7.5 8a2.5 2.5 0 0 1 0-5A4.8 8 0 0 1 12 8a4.8 8 0 0 1 4.5-5 2.5 2.5 0 0 1 0 5" />
        </svg>
      ),
    },
    {
      id: 'energy-shield',
      path: '/energy-shield',
      title: 'Energy Shield',
      badge: '3D Shader',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z" />
          <path d="m13 8-3 4h4l-3 4" />
        </svg>
      ),
    },
    {
      id: 'hero-select',
      path: '/hero-select',
      title: 'Hero Select',
      badge: '3D Character',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <rect x="6" y="3" width="12" height="8" rx="2" />
          <path d="M9 7h.01" />
          <path d="M15 7h.01" />
          <path d="M9 11v3h6v-3" />
          <path d="M7 21l2-7" />
          <path d="M17 21l-2-7" />
        </svg>
      ),
    },
    {
      id: 'lanternfall',
      path: '/lanternfall',
      title: 'Lanternfall',
      badge: 'Game Menu',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M10 21l1-12h2l1 12" />
          <path d="M8 21h8" />
          <path d="M10 5h4v4h-4z" />
          <path d="M12 3v2" />
          <path d="M16 7h5" />
          <path d="M3 7h5" />
        </svg>
      ),
    },
    {
      id: 'cove-pieces',
      path: '/cove-pieces',
      title: 'Cove Pieces',
      badge: 'Puzzle Game',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M4 4h7v7H4z" />
          <path d="M13 4h7v4h-3v3h-4z" />
          <path d="M4 13h4v3h3v4H4z" />
          <path d="M13 13h7v7h-7z" />
        </svg>
      ),
    },
    {
      id: 'armory',
      path: '/armory',
      title: 'Armory',
      badge: 'Loadout',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="12" cy="12" r="7" />
          <path d="M12 2v5" />
          <path d="M12 17v5" />
          <path d="M2 12h5" />
          <path d="M17 12h5" />
        </svg>
      ),
    },
    {
      id: 'range7',
      path: '/range7',
      title: 'Range 7',
      badge: 'Trainer',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <circle cx="12" cy="12" r="9" />
          <circle cx="12" cy="12" r="5" />
          <circle cx="12" cy="12" r="1" />
        </svg>
      ),
    },
  ];

  return (
    <nav className="showcase-nav-bar" aria-label="Showcase piece navigation">
      <div className="showcase-nav-pill">
        <span className="showcase-nav-label">Rive Showcase</span>
        <div className="showcase-nav-divider" aria-hidden="true" />
        
        <div className="showcase-nav-links">
          {routes.map((route) => {
            const isActive = currentPage === route.id;
            return (
              <a
                key={route.id}
                href={route.path}
                aria-current={isActive ? 'page' : undefined}
                aria-label={route.title}
                title={route.title}
                className={`showcase-nav-button ${isActive ? 'is-active' : ''}`}
                onClick={(e) => {
                  e.preventDefault();
                  onNavigate(route.id);
                }}
              >
                <span className="showcase-button-icon">{route.icon}</span>
                <span className="showcase-button-text">{route.title}</span>
              </a>
            );
          })}
        </div>
      </div>
    </nav>
  );
}
