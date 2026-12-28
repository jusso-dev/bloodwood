"""Ask a domain controller to find one, as DsGetDcName does (NetrDsrGetDcNameEx), with Impacket.

Usage: find_dc_check.py HOST RPC_PORT DOMAIN FLAGS    prints the answer or the error
"""
import signal
import sys
from impacket.dcerpc.v5 import nrpc, transport
from impacket.dcerpc.v5.dtypes import NULL

signal.alarm(20)
host, port, domain, flags = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4], 0)
d = transport.DCERPCTransportFactory(f"ncacn_ip_tcp:{host}[{port}]").get_dce_rpc()
d.connect()
d.bind(nrpc.MSRPC_UUID_NRPC)
try:
    r = nrpc.hDsrGetDcNameEx(d, NULL, domain + "\x00", NULL, NULL, flags)["DomainControllerInfo"]
    print("found", r["DomainControllerName"], hex(r["Flags"]))
except Exception as e:
    print("error", e)
