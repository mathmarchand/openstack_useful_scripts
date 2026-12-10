#!/bin/bash

# Backup the neutron configuration and log if there are inconsistencies
juju ssh -m openstack neutron-api/leader "
sudo cp /etc/neutron/neutron.conf /etc/neutron/neutron.conf.copy
sudo sed -i \"s/auth_section = .*/#auth_section = keystone_authtoken/g\" /etc/neutron/neutron.conf.copy
sudo neutron-ovn-db-sync-util --config-file /etc/neutron/neutron.conf.copy --config-file /etc/neutron/plugins/ml2/ml2_conf.ini --ovn-neutron_sync_mode log || :
"

# Backup current OVN databases
## Northbound
export nbdb=$(juju status -m openstack | grep idle | grep  "leader:.*ovnnb_db" | awk '{print $1}' | sed s/'*'//g)
juju run ${nbdb} pause
juju ssh ${nbdb} "sudo ovsdb-client backup unix:/var/run/ovn/ovnnb_db.sock OVN_Northbound > /tmp/ovnnb_backup.db"
juju ssh ${nbdb} "sudo gzip -9 /tmp/ovnnb_backup.db"
juju run ${nbdb} resume
juju scp ${nbdb}:/tmp/ovnnb_backup.db.gz .

## Southbound
export sbdb=$(juju status -m openstack | grep idle | grep  "leader:.*ovnsb_db" | awk '{print $1}' | sed s/'*'//g)
echo $sbdb
juju run ${sbdb} pause
juju ssh ${sbdb} "sudo tar -czvf /tmp/ovnsb_db.tar.gz -C /var/lib/ovn/ ovnsb_db.db"
juju run ${sbdb} resume
juju scp ${sbdb}:/tmp/ovnsb_db.tar.gz .

# Stop Neutron server
juju exec -a neutron-api -- sudo systemctl stop neutron-server

# Repair database inconsistencies
juju ssh -m openstack neutron-api/leader "
sudo neutron-ovn-db-sync-util --config-file /etc/neutron/neutron.conf.copy --config-file /etc/neutron/plugins/ml2/ml2_conf.ini --ovn-neutron_sync_mode repair
"

# Start Neutron server
juju exec -a neutron-api -- sudo systemctl start neutron-server

# Show Neutron server status
juju exec -a neutron-api -- sudo systemctl status neutron-server

# Cleanup
juju ssh -m openstack neutron-api/leader "
sudo rm /etc/neutron/neutron.conf.copy
"
