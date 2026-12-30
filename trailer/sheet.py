import cv2,glob,sys,numpy as np
L=sorted(glob.glob(sys.argv[1])); n=int(sys.argv[3]) if len(sys.argv)>3 else 3; im=[]
for p in L: a=cv2.imread(p); cv2.putText(a,p.split('/')[-1][:4],(8,22),0,.6,(255,255,255),1,cv2.LINE_AA); im.append(a)
while len(im)%n: im.append(np.zeros_like(im[0]))
cv2.imwrite(sys.argv[2],np.vstack([np.hstack(im[i:i+n]) for i in range(0,len(im),n)]),[1,90]); print(len(L))
