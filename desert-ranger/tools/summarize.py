import json, sys
for l in sys.stdin:
    if not l.startswith('{'): print(l, end=''); continue
    r = json.loads(l)
    print(f"{r['layer']:<12} v{r['vertices']:>4}/{r['budget']:<3} out{r['art_px_outside']:>5} transp{r['transparent_share']:>6} medAng{r['min_angle_median']:>5} <20:{r['under20']}")
