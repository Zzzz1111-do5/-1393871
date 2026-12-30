"""几张正片合成调完色竖着排：python gsheet.py 输出.jpg 列数 缩到多宽 帧…"""
import cv2,os,sys,numpy as np
os.environ["EW"]="1536"; sys.path.insert(0,'.'); import look2
S=os.environ['S']; out,n,w=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]); im=[]
for i in map(int,sys.argv[4:]):
    p=f"{S}/f/c2/follow_1536/{i:04d}.png"
    if os.path.exists(p): g=(look2.grade(cv2.imread(p),'dusk',i)*255).astype(np.uint8); g=cv2.resize(g,(w,int(w*.41875)),interpolation=cv2.INTER_AREA) if w<1536 else g.copy(); cv2.putText(g,str(i),(8,22),0,.6,(255,255,255),1,cv2.LINE_AA); im.append(g)
while len(im)%n: im.append(np.zeros_like(im[0]))
cv2.imwrite(out,np.vstack([np.hstack(im[i:i+n]) for i in range(0,len(im),n)]),[1,90]); print(len(im))
