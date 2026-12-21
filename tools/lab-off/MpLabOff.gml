// Product packages only (tools/lab-off/strip.sh): stands in for the lab files MpLab*.gml and MpExtLab*.gml, which are not shipped.
// The runtime files call these behind switches that only the lab sets, or once at start (the MMAPI debug registrations): nothing to do.
function mp_lab_register() {}
function mp_exs_lab_register() {}
function mp_exfg_lab_register() {}
function mp_lab_clk_frame(_clk, _dt_us) {}
function mp_lab_rec_frame() {}
function mp_lab_arec_frame() {}
function mp_lab_npc_rec_frame() {}
function mp_lab_npc_hop_frame() {}
function mp_lab_title_poll() {}
function mp_lab_title_load(_menu) {}
function mp_lab_mirror_io(_json) {}
function mp_lab_rtt_out(_s) {}
function mp_lab_rtt_in(_p) {}
function mp_lab_npc_shut_count(_g, _st) {}
function mp_lab_snd_replayed(_n, _idx) {}
function mt_lab_build() { return false; }
