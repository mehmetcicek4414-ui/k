#!/bin/bash
# Nöbetçi: ücretsiz küçük makine (1/8 çekirdek, 1 GB). Büyük ücretsiz makineyi yer açılana kadar kendisi dener.
# Önce a.sh bir kez çalışmış olmalı (anahtarlar ve ağ oradan gelir).
C=$OCI_TENANCY; A=hisse-rapor; N=hisse-nobetci; q="--raw-output --query"
al(){ "$@" 2>/dev/null | grep '^ocid1' | head -1; }
dur(){ echo "DURDU: $1"; [ -z "$2" ] || echo "$2" | tail -12; exit 1; }
canli="data[?\"lifecycle-state\"!='TERMINATED' && \"lifecycle-state\"!='TERMINATING'].id | [0]"
[ -n "$C" ] || dur "Bu komut Oracle Cloud Shell içinde çalışır"
[ -s depo ] && [ -s giris.pub ] && [ -s ilk.sh ] || dur "önce a.sh çalışmalı"
X=$(al oci compute instance list -c $C --display-name $A $q "$canli")
[ -z "$X" ] || { echo "BÜYÜK MAKİNE ZATEN AÇILMIŞ. GitHub'a eklenecek anahtar:"; cat depo.pub; exit 0; }
V=$(al oci network vcn list -c $C --display-name $A $q 'data[0].id'); S=$(al oci network subnet list -c $C --vcn-id "$V" $q 'data[0].id')
[ -n "$S" ] || dur "ağ yok, önce a.sh çalışmalı"
resim(){ al oci compute image list -c $C --operating-system "Canonical Ubuntu" --operating-system-version 24.04 --shape $1 --sort-by TIMECREATED --sort-order DESC $q 'data[0].id'; }
I=$(resim VM.Standard.A1.Flex); K=$(resim VM.Standard.E2.1.Micro); [ -n "$I" ] && [ -n "$K" ] || dur "Ubuntu bulunamadı"
D=$(oci iam availability-domain list -c $C --query 'data[].name | join(`" "`,@)' --raw-output)
cat > dene.sh <<DENE
#!/bin/bash
# 1 dakikada bir bölüm dener; büyük makine varsa ya da açılınca kendini kapatır
o(){ /opt/o/bin/oci --auth instance_principal --no-retry "\$@"; }
cd /opt/n; bitti(){ echo "\$(date) büyük makine var, nöbet bitti" >> kayit.txt; systemctl disable --now nobet.timer; exit 0; }
L=\$(o compute instance list -c $C --display-name $A 2>>hata.txt) || exit 1
echo "\$L" | grep '"lifecycle-state"' | grep -qvE 'TERMINATED|TERMINATING' && bitti
set -- $D; s=\$(cat sira 2>/dev/null || echo 0); echo \$(( (s+1) % \$# )) > sira; shift \$s
H=\$(o compute instance launch -c $C --availability-domain "\$1" --display-name $A --shape VM.Standard.A1.Flex --shape-config '{"ocpus":2,"memoryInGBs":12}' --image-id $I --subnet-id $S --assign-public-ip true --boot-volume-size-in-gbs 100 --ssh-authorized-keys-file giris.pub --user-data-file ilk.sh --query data.id --raw-output 2>&1)
echo "\$(date) \$1 \$(echo "\$H" | grep -oE '^ocid1.instance|[Cc]apacity|TooManyRequests|LimitExceeded|NotAuthorized[A-Za-z]*' | head -1)" >> kayit.txt
echo "\$H" | grep -q '^ocid1\.instance\.' && bitti
exit 0
DENE
cat > nobet-ilk.sh <<ILK
#!/bin/bash
export DEBIAN_FRONTEND=noninteractive HOME=/root
fallocate -l 2G /takas && chmod 600 /takas && mkswap /takas && swapon /takas && echo "/takas none swap sw 0 0" >> /etc/fstab
install -d -m 700 /opt/n
echo $(base64 -w0 dene.sh) | base64 -d > /opt/n/dene.sh
echo $(base64 -w0 ilk.sh) | base64 -d > /opt/n/ilk.sh
echo $(base64 -w0 giris.pub) | base64 -d > /opt/n/giris.pub
chmod 700 /opt/n/*.sh
for i in 1 2 3 4 5; do apt-get update && apt-get install -y python3-venv && break; sleep 20; done
python3 -m venv /opt/o; for i in 1 2 3 4 5; do /opt/o/bin/pip install -q --no-cache-dir oci-cli && break; sleep 20; done
printf '[Service]\nType=oneshot\nEnvironment=HOME=/root SUPPRESS_LABEL_WARNING=True\nTimeoutStartSec=300\nExecStart=/opt/n/dene.sh\n' > /etc/systemd/system/nobet.service
printf '[Timer]\nOnCalendar=*:0/1\n[Install]\nWantedBy=timers.target\n' > /etc/systemd/system/nobet.timer
systemctl daemon-reload; systemctl enable --now nobet.timer
ILK
bash -n dene.sh && bash -n nobet-ilk.sh || dur "dosya hatası"
M=$(al oci compute instance list -c $C --display-name $N $q "$canli")
if [ -z "$M" ]; then for d in $D; do
H=$(oci compute instance launch -c $C --availability-domain $d --display-name $N --shape VM.Standard.E2.1.Micro --image-id $K --subnet-id $S --assign-public-ip true --boot-volume-size-in-gbs 50 --ssh-authorized-keys-file giris.pub --user-data-file nobet-ilk.sh --no-retry --query data.id --raw-output 2>&1)
M=$(echo "$H" | grep -o '^ocid1\.instance\.[^ ]*' | head -1); [ -z "$M" ] || break; echo "$d olmadı"; done; fi
[ -n "$M" ] || dur "nöbetçi makine açılamadı" "$H"
G=$(al oci iam dynamic-group list --name $N $q 'data[0].id'); R="instance.id = '$M'"
if [ -z "$G" ]; then H=$(oci iam dynamic-group create --name $N --description "Hisse nöbetçisi" --matching-rule "$R" 2>&1) || dur "yetki grubu açılamadı" "$H"
else H=$(oci iam dynamic-group update --dynamic-group-id $G --matching-rule "$R" --force 2>&1) || dur "yetki grubu yenilenemedi" "$H"; fi
P=$(al oci iam policy list -c $C --name $N $q 'data[0].id')
if [ -z "$P" ]; then H=$(oci iam policy create -c $C --name $N --description "Nöbetçi yalnız makine açabilir" --statements "[\"Allow dynamic-group $N to manage instance-family in tenancy\",\"Allow dynamic-group $N to use virtual-network-family in tenancy\",\"Allow dynamic-group $N to use volume-family in tenancy\"]" 2>&1) || dur "yetki verilemedi" "$H"; fi
echo; echo "NÖBETÇİ KURULDU. Telefon kapatılabilir."; echo "GitHub'a eklenecek anahtar (gizli değil):"; cat depo.pub
