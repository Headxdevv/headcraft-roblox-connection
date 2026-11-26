--!strict
local Ring = {}; Ring.__index = Ring
function Ring.new(capacity: number) assert(capacity > 0, "Kapazität muss positiv sein"); return setmetatable({ _capacity = capacity, _values = {} :: {any}, _next = 1, _count = 0 }, Ring) end
function Ring:Push(value: any) self._values[self._next] = value; self._next = self._next % self._capacity + 1; self._count = math.min(self._count + 1, self._capacity) end
function Ring:ToArray(newestFirst: boolean?)
	local out = {}; for i = 1, self._count do local index = (self._next - 1 - i) % self._capacity + 1; table.insert(out, self._values[index]) end
	if newestFirst == false then local n = #out; for i = 1, math.floor(n / 2) do out[i], out[n - i + 1] = out[n - i + 1], out[i] end end
	return out
end
function Ring:Clear() table.clear(self._values); self._next = 1; self._count = 0 end
function Ring:Size() return self._count end
return Ring
