import json,collections as C,sys
b=json.load(open("data_raw/buildings.json"))["elements"]
print(len(b),C.Counter(e["type"] for e in b),"nodes",sum(len(e.get("geometry",[])) for e in b))
print("parts",sum("building:part" in e["tags"] for e in b))
for k in("building","building:levels","height","roof:shape","building:material","building:colour"):
    c=C.Counter(e["tags"][k] for e in b if k in e["tags"]);print(k,sum(c.values()),c.most_common(14))
n=[]
for e in b:
    t=e["tags"]
    if "name" in t and e.get("bounds"):
        o=e["bounds"];n.append(((o["maxlat"]-o["minlat"])*(o["maxlon"]-o["minlon"])*1e8,t["name"],e["type"],e["id"],t.get("building:levels"),t.get("height"),round(o["minlat"],5),round(o["minlon"],5)))
import re
for x in sorted(n,reverse=True):
    if re.search(r"City Hall|Titanic|Grand Central|Obel|Lanyon|Waterfront|SSE|Odyssey|Albert|Assembly|Crumlin|Queen's Film|Europa|Victoria Square|St Anne|Belfast Cathedral|Ulster Museum|Palm House|Custom House|Opera|Stadium|St George's|Kremlin|Samson|Goliath|Gaol|Nomadic|Whitla|Lagan|Windsor House|City Hospital|Paint Hall|Drawing",x[1]): print(x[1:])
r=json.load(open("data_raw/roads.json"))["elements"]
print(len(r),C.Counter(e["tags"].get("highway") or "rail" for e in r).most_common(30))
print("bridge",sum("bridge" in e["tags"] for e in r),"tunnel",sum("tunnel" in e["tags"] for e in r))
a=json.load(open("data_raw/areas.json"))["elements"]
c=C.Counter()
for e in a:
    for k in("natural","waterway","landuse","leisure","amenity","man_made"):
        if k in e["tags"]: c[(e["type"],k,e["tags"][k])]+=1
print(c.most_common(45))
p=json.load(open("data_raw/points.json"))["elements"]
c=C.Counter()
for e in p:
    for k in("natural","highway","place","tourism","historic","man_made","amenity"):
        if k in e["tags"]: c[(k,e["tags"][k])]+=1
print(c.most_common(45))
for e in p:
    if e["tags"].get("man_made")=="crane" or e["tags"].get("place") in("suburb","quarter","neighbourhood"): print(e["tags"].get("name"),e["tags"].get("height"),e.get("lat") or e.get("center"),e.get("lon"),end="; ")
