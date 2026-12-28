import numpy as np,sys
from PIL import Image
from scipy.ndimage import gaussian_filter
ims=[]
for f in sys.argv[2:]:
    h=np.load(f)*0.33; h=gaussian_filter(h,0.8,mode="wrap"); gy,gx=np.gradient(h); n=np.stack([-gx,-gy,np.ones_like(h)],-1); n/=np.linalg.norm(n,axis=-1,keepdims=True)
    l=np.array([0.75,0.45,0.42]); l/=np.linalg.norm(l); s=np.clip((n*l).sum(-1),0,1); I=Image.fromarray((np.clip(0.12+s*0.95,0,1)*255).astype(np.uint8)).resize((640,640),Image.LANCZOS); ims.append(I)
S=Image.new("L",(640*len(ims),640)); [S.paste(i,(k*640,0)) for k,i in enumerate(ims)]; S.save(sys.argv[1])
