#建立 pubkey
ssh-keygen -t ed25519 -C "teacher-ca-demo"

#顯示pubkey
type $HOME\.ssh\id_ed25519.pub


mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo 'ssh-ed25519 AAAA...老師的公鑰...' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys

#登入
ssh teacher@140.117.168.141

#下載code
git clone https://github.com/930727fre/ca.git

# 執行
cd ~/ca
./run_docker.sh