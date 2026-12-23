f=~/Downloads/wifi_measure.txt;
{
  echo "=== SPEED ===";
  for i in 1 2 3;
  do networkQuality -c;
  echo;
  done;
  echo "=== WIFI ===";
  system_profiler SPAirPortDataType;
  echo "=== SSID ===";
  ipconfig getsummary en0;
  echo "=== ARP ===";
  arp -a;
  netstat -rn | grep default;
  echo "=== NETTOP ===";
  nettop -P -L 2 -s 10 -x;
} > "$f";
echo Done
