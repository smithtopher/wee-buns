import urllib.request,urllib.parse,time,sys,os,math
B="54.572,-5.972,54.624,-5.880"
Q={
"buildings":f'[out:json][timeout:170];(way["building"]({B});relation["building"]["type"="multipolygon"]({B});way["building:part"]({B}););out body geom;',
"roads":f'[out:json][timeout:170];(way["highway"]({B});way["railway"~"rail|light_rail"]({B}););out body geom;',
"areas":f'[out:json][timeout:170];(way["natural"~"water|wood|scrub|coastline|mud"]({B});relation["natural"="water"]({B});way["waterway"]({B});relation["waterway"="riverbank"]({B});way["landuse"]({B});relation["landuse"]({B});way["leisure"~"park|pitch|garden|playground|golf_course|nature_reserve"]({B});relation["leisure"~"park|garden"]({B});way["amenity"="parking"]({B});way["man_made"~"pier|bridge"]({B}););out body geom;',
"points":f'[out:json][timeout:170];(node["natural"="tree"]({B});node["highway"~"traffic_signals|bus_stop|street_lamp|crossing"]({B});node["place"]({B});nwr["tourism"]["name"]({B});nwr["historic"]["name"]({B});nwr["man_made"~"crane|tower|chimney|mast"]({B});nwr["amenity"~"pub|police|hospital|theatre|university|fuel|place_of_worship|fire_station|bar|courthouse|townhall|library"]["name"]({B});nwr["shop"]["name"]({B}););out body center;'}
H=["https://overpass-api.de/api/interpreter","https://overpass.kumi.systems/api/interpreter","https://overpass.private.coffee/api/interpreter"]
for k,q in Q.items():
    f=f"data_raw/{k}.json"
    if os.path.exists(f): continue
    for i in range(9):
        try:
            r=urllib.request.Request(H[i%3],data=urllib.parse.urlencode({"data":q}).encode(),headers={"User-Agent":"osm-world-builder/1.0","Accept":"*/*"})
            d=urllib.request.urlopen(r,timeout=200).read()
            if b'"elements"' not in d or b'"remark"' in d[-500:]: raise Exception(d[-300:])
            open(f,"wb").write(d);print(k,len(d),H[i%3],flush=True);break
        except Exception as e: print(k,H[i%3],str(e)[:200],flush=True);time.sleep(6)
z=13
def t(lat,lon):
    n=2**z;return (lon+180)/360*n,(1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n
x0,y0=t(54.70,-6.10);x1,y1=t(54.50,-5.75)
for x in range(int(x0),int(x1)+1):
    for y in range(int(y0),int(y1)+1):
        f=f"data_raw/t_{z}_{x}_{y}.png"
        if not os.path.exists(f): open(f,"wb").write(urllib.request.urlopen(f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png",timeout=60).read())
print("tiles",int(x0),int(x1),int(y0),int(y1))
