#ifndef SnowBridge_h
#define SnowBridge_h
#include <stdint.h>
/* Per-command handle. Only ephemeral key material and binary vehicle messages
   go through this interface. The Fleet API token stays in Swift. */
extern uintptr_t SnowStart(const char *vin,const char *op,double value,double lat,double lon,const unsigned char *key,int n);
extern uintptr_t SnowStartPair(const char *vin,double left,double right,const unsigned char *key,int n);
extern uintptr_t SnowStartPlan(const char *vin,const char *op,uint64_t id,int mask,int first,int last,int once,int enabled,double lat,double lon,const char *name,const unsigned char *key,int n);
extern int SnowNext(uintptr_t id,unsigned char *buf,int used,int capacity);
extern void SnowClose(uintptr_t id);
/* Typed read-only vehicle monitor. 0 = wait, 1..16384 = radio frame,
   65536 + length = projected vehicle sample, negative = terminal outcome. */
extern uintptr_t LaneReaderOpen(const char *vin, const unsigned char *key, int n);
extern uintptr_t LaneReaderRenew(uintptr_t id);
extern int LaneReaderBegin(uintptr_t id, int category);
extern int LaneReaderAccept(uintptr_t id, const unsigned char *data, int n);
extern int LaneReaderTake(uintptr_t id, unsigned char *buf, int capacity);
extern void LaneReaderClose(uintptr_t id);
/* Pure local codecs for an optional, user-initiated iOS monitor pairing.
   No private key, reader handle, transport or role selector. */
extern int LaneMonitorOffer(const unsigned char *publicKey, int n, unsigned char *dst, int capacity);
extern int LaneMonitorIssue(const unsigned char *src, int n);
extern int LaneDriverOffer(const unsigned char *publicKey, int n, unsigned char *dst, int capacity);
/* Single authenticated local operation. Close with SnowClose. Never use
   this handle for a server command or pass a command to a reader handle. */
extern uintptr_t LaneActionOpen(const char *vin,const char *op,double value,double passenger,const unsigned char *key,int n);
extern int LaneActionAccept(uintptr_t id,const unsigned char *src,int n);
extern int LaneActionTake(uintptr_t id,unsigned char *dst,int capacity);
#endif
