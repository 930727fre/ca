# 產生 key（三個問題全部按 Enter）
ssh-keygen -t ed25519 -C "teacher-ca-demo"
# 顯示公鑰，整行複製寄給你
type $HOME\.ssh\id_ed25519.pub


#登入
ssh teacher@140.117.168.130

# 下載 code，資料夾名稱和文件一致
git clone https://github.com/930727fre/ca.git M153040029_source_code

#執行
cd ~/M153040029_source_code
nohup ./run_docker.sh > run.log 2>&1 &
tail -f run.log