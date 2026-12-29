// Reference of the reorder buffer instructions: a list of the instructions in flight, kept from
// what enters (p_d*), finishes (p_fin) and leaves (p_c*, p_fl) the reorder buffer. Written from
// the definitions in docs/design-notes.md, not from the RTL:
//   SBSNAP  bit r: the newest writer of xr in flight has not delivered its value
//   SBBUSY  that bit for the register number in rs1
//   ROBOCC  instructions in flight       ROBHID  instructions retired so far (modulo 2^32)
//   SBLATE  finished instructions with an unfinished older one, two clocks earlier
//   SBOOO   instructions that finished while an older one was unfinished, counted three clocks after they are seen as finished
#pragma once
#include <cstdint>
#include <deque>
struct RobRef {
  struct E { int tag, rd; bool we, done, cus; uint32_t val; int f3; };
  std::deque<E> q; std::deque<E> ret; uint32_t retired = 0, ooo = 0, l1 = 0, l2 = 0, o1 = 0, o2 = 0; int fin[4] = {-1, -1, -1, -1};
  uint32_t snap() { uint32_t s = 0, seen = 0; for (int i = (int)q.size() - 1; i >= 0; i--) if (q[i].we && !(seen >> q[i].rd & 1)) { seen |= 1u << q[i].rd; if (!q[i].done) s |= 1u << q[i].rd; } return s; }
  template <class T> void cycle(T &t) {
    // state of this cycle
    uint32_t late = 0, cnt = 0; bool nd = false;
    for (auto &e : q) { if (nd && e.done) late++; for (int k = 0; k < 4; k++) if (fin[k] == e.tag && nd && e.done) cnt++; nd |= !e.done; }
    uint32_t vo = ooo; ooo += o2; o2 = o1; o1 = cnt;            // counted later
    E a{(int)t.p_tail, (int)t.p_rda, (bool)t.p_wea, false, (bool)t.p_cus, 0, (int)t.p_f3}, b{(int)(t.p_tail + 1) & 15, (int)t.p_rdb, (bool)t.p_web, false, false, 0, 0};
    if (t.p_da && t.p_cus) a.val = a.f3 == 0 || a.f3 == 2 ? snap() : a.f3 == 1 ? vo : a.f3 == 3 ? l2 : a.f3 == 4 ? (uint32_t)q.size() : retired;
    l2 = l1; l1 = late;
    // end of the cycle
    for (int k = 0; k < 4; k++) { fin[k] = -1; if (t.p_fin >> k & 1) { int g = t.p_ftag >> (4 * k) & 15; for (auto &e : q) if (e.tag == g) { e.done = true; fin[k] = g; } } }
    for (int k = 0; k < t.p_ca + t.p_cb; k++) { if (q.front().cus) ret.push_back(q.front()); q.pop_front(); retired++; }
    if (t.p_ser) retired++;
    if (t.p_fl) q.clear();
    if (t.p_da) q.push_back(a); if (t.p_db) q.push_back(b);
  }
};
