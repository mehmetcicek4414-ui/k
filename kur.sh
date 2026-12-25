#!/bin/bash
# Ücretsiz makine: 2 çekirdek, 12 GB, 100 GB disk. Yeniden çalıştırılırsa kaldığı yerden devam eder.
C=$OCI_TENANCY; A=hisse-rapor; q="--raw-output --query"
[ -n "$C" ] || { echo "Bu komut Oracle Cloud Shell içinde çalışır"; exit 1; }
al(){ "$@" 2>/dev/null | grep '^ocid1' | head -1; }
dur(){ echo "DURDU: $1"; exit 1; }
G=mehmetcicek4414-ui
[ -f depo ] || ssh-keygen -q -t ed25519 -N "" -C $A -f depo
[ -f giris ] || ssh-keygen -q -t ed25519 -N "" -C giris -f giris
[ -s depo ] && [ -s giris.pub ] || dur "anahtar üretilemedi"
VAR=$(al oci compute instance list -c $C --display-name $A $q "data[?\"lifecycle-state\"!='TERMINATED' && \"lifecycle-state\"!='TERMINATING'].id | [0]")
if [ -z "$VAR" ]; then
V=$(al oci network vcn list -c $C --display-name $A $q 'data[0].id')
[ -n "$V" ] || V=$(al oci network vcn create -c $C --display-name $A --cidr-blocks '["10.0.0.0/16"]' --wait-for-state AVAILABLE $q data.id)
[ -n "$V" ] || dur "ağ açılamadı"
W=$(al oci network internet-gateway list -c $C --vcn-id $V $q 'data[0].id')
[ -n "$W" ] || W=$(al oci network internet-gateway create -c $C --vcn-id $V --is-enabled true --wait-for-state AVAILABLE $q data.id)
[ -n "$W" ] || dur "internet kapısı açılamadı"
R=$(al oci network vcn get --vcn-id $V $q 'data."default-route-table-id"')
oci network route-table update --rt-id $R --force --route-rules "[{\"destination\":\"0.0.0.0/0\",\"destinationType\":\"CIDR_BLOCK\",\"networkEntityId\":\"$W\"}]" >/dev/null || dur "yönlendirme"
S=$(al oci network subnet list -c $C --vcn-id $V $q 'data[0].id')
[ -n "$S" ] || S=$(al oci network subnet create -c $C --vcn-id $V --cidr-block 10.0.0.0/24 --wait-for-state AVAILABLE $q data.id)
[ -n "$S" ] || dur "alt ağ açılamadı"
I=$(al oci compute image list -c $C --operating-system "Canonical Ubuntu" --operating-system-version 24.04 --shape VM.Standard.A1.Flex --sort-by TIMECREATED --sort-order DESC $q 'data[0].id')
[ -n "$I" ] || dur "Ubuntu bulunamadı"
cat > ilk.sh <<ILK
#!/bin/bash
export DEBIAN_FRONTEND=noninteractive HOME=/root
fallocate -l 4G /takas && chmod 600 /takas && mkswap /takas && swapon /takas && echo "/takas none swap sw 0 0" >> /etc/fstab
apt-get update; apt-get install -y git python3-venv
install -d -m 700 /root/.ssh; echo $(base64 -w0 depo) | base64 -d > /root/.ssh/depo; chmod 600 /root/.ssh/depo
printf 'Host github.com\n IdentityFile /root/.ssh/depo\n StrictHostKeyChecking accept-new\n' > /root/.ssh/config
printf '#!/bin/bash\ncd /opt/rapor 2>/dev/null || { git clone git@github.com:$G/$A.git /opt/rapor && cd /opt/rapor; } || exit 1\ngit pull -q --ff-only; [ ! -f makine/calis.sh ] || bash makine/calis.sh\n' > /usr/local/bin/rapor
chmod +x /usr/local/bin/rapor
printf '[Service]\nType=oneshot\nEnvironment=HOME=/root\nExecStart=/usr/local/bin/rapor\n' > /etc/systemd/system/rapor.service
printf '[Timer]\nOnCalendar=*:0/5\n[Install]\nWantedBy=timers.target\n' > /etc/systemd/system/rapor.timer
systemctl daemon-reload; systemctl enable --now rapor.timer
ILK
D=$(oci iam availability-domain list -c $C --query 'data[].name | join(`" "`,@)' --raw-output)
for t in $(seq 1 600); do for d in $D; do
H=$(oci compute instance launch -c $C --availability-domain $d --display-name $A --shape VM.Standard.A1.Flex --shape-config '{"ocpus":2,"memoryInGBs":12}' --image-id $I --subnet-id $S --assign-public-ip true --boot-volume-size-in-gbs 100 --ssh-authorized-keys-file giris.pub --user-data-file ilk.sh --query data.id --raw-output 2>&1)
VAR=$(echo "$H" | grep -o '^ocid1\.instance\.[^ ]*' | head -1); [ -z "$VAR" ] || break 2
case "$H" in *[Cc]apacity*|*TooManyRequests*) echo "$(date +%H:%M) $d dolu, yeniden denenecek";; *) echo "$H" | tail -15; dur "makine açılamadı";; esac
sleep 20; done; done; fi
[ -n "$VAR" ] || dur "boş yer çıkmadı, aynı komut yeniden çalıştırılabilir"
echo; echo "MAKİNE TAMAM. GitHub'a eklenecek anahtar (gizli değil):"; cat depo.pub
