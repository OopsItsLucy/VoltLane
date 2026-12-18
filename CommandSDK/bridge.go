package main

/*
#include <stdint.h>
*/
import "C"
import (
	"runtime/cgo"
	"unsafe"
)

func startPrepared(c command, key *C.uchar, n C.int) (out C.uintptr_t) {
	defer func() {
		if recover() != nil {
			out = 0
		}
	}()
	if key == nil || n != 32 {
		return 0
	}
	secret := C.GoBytes(unsafe.Pointer(key), n)
	defer clear(secret)
	p := newPipe(c, secret)
	if p == nil {
		return 0
	}
	return C.uintptr_t(cgo.NewHandle(p))
}

//export SnowStart
func SnowStart(vin, op *C.char, value, lat, lon C.double, key *C.uchar, n C.int) C.uintptr_t {
	if vin == nil || op == nil {
		return 0
	}
	return startPrepared(command{vin: C.GoString(vin), op: C.GoString(op), value: float64(value), lat: float64(lat), lon: float64(lon)}, key, n)
}

//export SnowStartPair
func SnowStartPair(vin *C.char, left, right C.double, key *C.uchar, n C.int) C.uintptr_t {
	if vin == nil {
		return 0
	}
	return startPrepared(command{vin: C.GoString(vin), op: "dualTemp", value: float64(left), passenger: float64(right)}, key, n)
}

//export SnowStartPlan
func SnowStartPlan(vin, op *C.char, id C.uint64_t, mask, first, last, once, enabled C.int, lat, lon C.double, name *C.char, key *C.uchar, n C.int) C.uintptr_t {
	if vin == nil || op == nil || name == nil || once < 0 || once > 1 || enabled < 0 || enabled > 1 {
		return 0
	}
	plan := &schedule{id: uint64(id), mask: int32(mask), first: int32(first), last: int32(last), once: once != 0, enabled: enabled != 0, name: C.GoString(name)}
	return startPrepared(command{vin: C.GoString(vin), op: C.GoString(op), lat: float64(lat), lon: float64(lon), plan: plan}, key, n)
}

//export LaneActionOpen
func LaneActionOpen(vin, op *C.char, value, passenger C.double, key *C.uchar, n C.int) (out C.uintptr_t) {
	defer func() {
		if recover() != nil {
			out = 0
		}
	}()
	if vin == nil || op == nil || key == nil || n != 32 {
		return 0
	}
	secret := C.GoBytes(unsafe.Pointer(key), n)
	defer clear(secret)
	c := command{vin: C.GoString(vin), op: C.GoString(op), value: float64(value), passenger: float64(passenger)}
	p := openPipe(c, secret, true)
	if p == nil {
		return 0
	}
	return C.uintptr_t(cgo.NewHandle(p))
}

//export LaneActionAccept
func LaneActionAccept(id C.uintptr_t, buf *C.uchar, n C.int) (result C.int) {
	defer func() {
		if recover() != nil {
			result = 0
		}
	}()
	if id == 0 || buf == nil || n <= 0 || n > nearbyLimit {
		return 0
	}
	if cgo.Handle(id).Value().(*pipe).radioInput(C.GoBytes(unsafe.Pointer(buf), n)) {
		return 1
	}
	return 0
}

//export LaneActionTake
func LaneActionTake(id C.uintptr_t, buf *C.uchar, capacity C.int) (result C.int) {
	defer func() {
		if recover() != nil {
			result = invalid
		}
	}()
	if id == 0 || buf == nil || capacity != nearbyLimit {
		return invalid
	}
	data, code := cgo.Handle(id).Value().(*pipe).radioNext()
	if len(data) > int(capacity) {
		return invalid
	}
	if len(data) > 0 {
		copy(unsafe.Slice((*byte)(unsafe.Pointer(buf)), int(capacity)), data)
	}
	return C.int(code)
}

//export SnowNext
func SnowNext(id C.uintptr_t, buf *C.uchar, used, capacity C.int) (result C.int) {
	defer func() {
		if recover() != nil {
			result = invalid
		}
	}()
	if id == 0 || buf == nil || capacity != maxPacket || used < 0 || used > capacity {
		return invalid
	}
	p := cgo.Handle(id).Value().(*pipe)
	if p.local {
		return invalid
	}
	reply := C.GoBytes(unsafe.Pointer(buf), used)
	data, status := p.next(reply)
	if len(data) > int(capacity) {
		return invalid
	}
	if len(data) > 0 {
		copy(unsafe.Slice((*byte)(unsafe.Pointer(buf)), int(capacity)), data)
	}
	return C.int(status)
}

//export SnowClose
func SnowClose(id C.uintptr_t) {
	defer func() { _ = recover() }()
	if id == 0 {
		return
	}
	h := cgo.Handle(id)
	p := h.Value().(*pipe)
	p.cancel()
	h.Delete()
}
func main() {}
