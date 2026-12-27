-- A stdio peer for initialization tests. Record the actual request before
-- decoding it so an empty JSON object cannot be mistaken for an empty list.
local path = assert(arg[1])
while true do
  local length
  while true do
    local header = io.read("*l")
    if not header then return end
    if header:match("^%s*$") then break end
    length = header:lower():match("^content%-length:%s*(%d+)") or length
  end
  local body = assert(io.read(assert(tonumber(length))))
  local message = vim.json.decode(body)
  if message.method == "exit" then return end
  if message.id then
    local result = vim.NIL
    if message.method == "initialize" then
      assert(vim.fn.writefile({ body }, path) == 0)
      result = { capabilities = arg[2] and { positionEncoding = arg[2] } or vim.empty_dict() }
    end
    local reply = vim.json.encode({ jsonrpc = "2.0", id = message.id, result = result })
    io.write("Content-Length: ", #reply, "\r\n\r\n", reply)
    io.flush()
  end
end
