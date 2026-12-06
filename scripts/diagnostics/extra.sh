#!/bin/sh
# Extra diagnostics, run by bootlog on every iteration (lives on BOOT partition).
D="busybox devmem"
echo "PRG_ETH0  (0xc1108140) = $($D 0xc1108140)"
echo "PRG_ETH1  (0xc1108144) = $($D 0xc1108144)"
echo "PREG_ETH  (0xc1108108) = $($D 0xc1108108)"
echo "HHI_ETH_CLK_CNTL (0xc11041d8) = $($D 0xc11041d8)"
echo "HHI_MEM_PD_REG0  (0xc1104100) = $($D 0xc1104100)"
for r in 0 1 2 3 4 5 6 7 8 9; do
  a=$(printf '0x%x' $((0xc11080b0 + r*4)))
  echo "PERIPHS_PIN_MUX_$r ($a) = $($D $a)"
done
echo "== clk summary (eth/mpll)"
grep -E 'mpll|eth|rgmii|m250|fclk_div2 ' /sys/kernel/debug/clk/clk_summary 2>/dev/null || {
  mount -t debugfs none /sys/kernel/debug 2>/dev/null
  grep -E 'mpll|eth|rgmii|m250|fclk_div2 ' /sys/kernel/debug/clk/clk_summary 2>/dev/null; }
echo "== phy regs (mdio via ethtool not available) / stats"
cat /sys/class/net/eth0/statistics/rx_packets /sys/class/net/eth0/statistics/tx_packets /sys/class/net/eth0/statistics/rx_errors 2>/dev/null
