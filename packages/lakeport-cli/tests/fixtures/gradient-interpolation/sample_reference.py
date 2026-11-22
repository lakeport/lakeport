"""Sample original browser screenshot pixels using capture.js device coordinates."""
import json,sys,pathlib
from PIL import Image
metadata_path,png_path,output=map(pathlib.Path,sys.argv[1:])
metadata=json.loads(metadata_path.read_text());image=Image.open(png_path).convert('RGBA')
frame=metadata['frame'];dpr=metadata['dpr']
assert metadata['scroll']=={'x':0,'y':0}
assert image.width>=round(frame['width']*dpr) and image.height>=round(frame['height']*dpr),'Use original, full-resolution browser PNG; no resized previews'
for case in metadata['cases']:
 for point in case['samples']:
  x,y=point['device']['x'],point['device']['y']
  assert 0<=x<image.width and 0<=y<image.height
  point['rgba']=list(image.getpixel((x,y)))
metadata['sourcePNG']={'name':png_path.name,'width':image.width,'height':image.height}
import hashlib
metadata['sourcePNG']['sha256']=hashlib.sha256(png_path.read_bytes()).hexdigest()
metadata['captureMetadataSHA256']=hashlib.sha256(metadata_path.read_bytes()).hexdigest()
output.write_text(json.dumps(metadata,indent=2)+'\n')
