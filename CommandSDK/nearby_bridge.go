package main

/*
#include <stdint.h>
*/
import "C"

import (
	"runtime/cgo"
	"unsafe"
)

func encodeOffer(public *C.uchar, n C.int, dst *C.uchar, capacity C.int, encode func([]byte) []byte) (result C.int) {
	defer func() {
		if recover() != nil {
			result = 0
		}
	}()
	if public == nil || n != 65 || dst == nil || capacity != offerLimit {
		return 0
	}
	packet := encode(C.GoBytes(unsafe.Pointer(public), n))
	if len(packet) == 0 || len(packet) > int(capacity) {
		return 0
	}
	return C.int(copy(unsafe.Slice((*byte)(unsafe.Pointer(dst)), int(capacity)), packet))
}

//export LaneMonitorOffer
func LaneMonitorOffer(public *C.uchar, n C.int, dst *C.uchar, capacity C.int) C.int {
	return encodeOffer(public, n, dst, capacity, monitorOffer)
}

//export LaneDriverOffer
func LaneDriverOffer(public *C.uchar, n C.int, dst *C.uchar, capacity C.int) C.int {
	return encodeOffer(public, n, dst, capacity, driverOffer)
}

//export LaneMonitorIssue
func LaneMonitorIssue(src *C.uchar, n C.int) (result C.int) {
	defer func() {
		if recover() != nil {
			result = 0
		}
	}()
	if src == nil || n <= 0 || n > 1024 {
		return 0
	}
	return C.int(monitorIssue(C.GoBytes(unsafe.Pointer(src), n)))
}

//export LaneReaderOpen
func LaneReaderOpen(vin *C.char, key *C.uchar, n C.int) (result C.uintptr_t) {
	defer func() {
		if recover() != nil {
			result = 0
		}
	}()
	if vin == nil || key == nil || n != 32 {
		return 0
	}
	secret := C.GoBytes(unsafe.Pointer(key), n)
	defer clear(secret)
	r := makeNearby(C.GoString(vin), secret)
	if r == nil {
		return 0
	}
	return C.uintptr_t(cgo.NewHandle(r))
}

// New radio sessions never reuse packets, counters or an awake result.
// The in-memory key can only initialise another read-only reader.
//
//export LaneReaderRenew
func LaneReaderRenew(id C.uintptr_t) (result C.uintptr_t) {
	defer func() {
		if recover() != nil {
			result = 0
		}
	}()
	old := cgo.Handle(id).Value().(*nearbyReader)
	fresh := openNearby(old.vin, old.key)
	if fresh == nil {
		return 0
	}
	return C.uintptr_t(cgo.NewHandle(fresh))
}

//export LaneReaderBegin
func LaneReaderBegin(id C.uintptr_t, k C.int) (result C.int) {
	defer func() {
		if recover() != nil {
			result = 0
		}
	}()
	if cgo.Handle(id).Value().(*nearbyReader).start(readKind(k)) {
		return 1
	}
	return 0
}

//export LaneReaderAccept
func LaneReaderAccept(id C.uintptr_t, data *C.uchar, n C.int) (result C.int) {
	defer func() {
		if recover() != nil {
			result = 0
		}
	}()
	if data == nil || n <= 0 || n > nearbyLimit {
		return 0
	}
	if cgo.Handle(id).Value().(*nearbyReader).input(C.GoBytes(unsafe.Pointer(data), n)) {
		return 1
	}
	return 0
}

//export LaneReaderTake
func LaneReaderTake(id C.uintptr_t, buf *C.uchar, capacity C.int) (result C.int) {
	defer func() {
		if recover() != nil {
			result = readBad
		}
	}()
	if buf == nil || capacity != nearbyLimit {
		return readBad
	}
	e := cgo.Handle(id).Value().(*nearbyReader).take()
	if len(e.data) > int(capacity) {
		return readBad
	}
	if len(e.data) > 0 {
		copy(unsafe.Slice((*byte)(unsafe.Pointer(buf)), int(capacity)), e.data)
	}
	return C.int(e.code)
}

//export LaneReaderClose
func LaneReaderClose(id C.uintptr_t) {
	defer func() { _ = recover() }()
	h := cgo.Handle(id)
	r := h.Value().(*nearbyReader)
	r.cancel()
	h.Delete()
}
